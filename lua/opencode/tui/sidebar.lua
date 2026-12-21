-- Right-hand sidebar for the opencode.nvim panel, like the opencode TUI's.
--
--   top:    Context (tokens, % of the model's context, cost), MCP servers with
--           their status, LSP clients (Neovim's own; the server has no LSP API)
--   bottom: Modified Files of the active session with +adds / -dels
--
-- It opens/closes together with the panel (<C-\> toggle, <Esc>, hide/restore)
-- by wrapping the plugin's window functions in opencode.ui.ui, and takes its
-- width from the chat so chat + sidebar keep the panel's usual width.
-- <C-x>b (or <C-x>s) in the panel shows/hides only the sidebar (remembered while nvim runs).
--
-- Inside the sidebar: <CR> on a file opens the plugin's review diff for it,
-- <CR> on an MCP server connects/disconnects it, q / <Esc> close the panel.

local M = {}

local WIDTH = 36
local MCP_POLL_MS = 15000
local MIN_CHAT_WIDTH = 40

local ns = vim.api.nvim_create_namespace('opencode-tui-sidebar')

local enabled = true -- <C-x>b preference
local sb = nil ---@type {top_win: integer, files_win: integer, output_win: integer}?
local bufs = {} ---@type {top?: integer, files?: integer}
local data = {
  mcp = nil, ---@type table<string, {status: string, error?: string}>?
  files = nil, ---@type {file: string, additions: integer, deletions: integer, status: string}[]?
  files_error = nil, ---@type string?
}
local rows = { top = {}, files = {} } -- line (1-based) -> item
local timer = nil
local generation = 0

local function state()
  return require('opencode.state')
end

local function connection()
  local conn = state().opencode_server
  return conn and conn.operations and conn or nil
end

local function location()
  return { directory = state().current_cwd or vim.fn.getcwd() }
end

local function util()
  return require('opencode.util')
end

local function is_open()
  return sb ~= nil and vim.api.nvim_win_is_valid(sb.top_win) and vim.api.nvim_win_is_valid(sb.files_win)
end

local function panel_windows()
  local w = state().windows
  if w and w.output_win and vim.api.nvim_win_is_valid(w.output_win) and w.position == 'right' then
    return w
  end
end

-- Rendering ----------------------------------------------------------------

---@param n number
local function fmt_tokens(n)
  if n >= 1e6 then
    return string.format('%.1fM', n / 1e6)
  elseif n >= 1e3 then
    return string.format('%.1fk', n / 1e3)
  end
  return tostring(math.floor(n))
end

local function context_limit()
  local id = state().current_model
  local provider, model = type(id) == 'string' and id:match('^([^/]+)/(.+)$')
  if not provider then
    return nil
  end
  local ok, info = pcall(require('opencode.config_file').get_model_info, provider, model)
  return ok and info and info.limit and tonumber(info.limit.context) or nil
end

--- Shorten a path from the left so it fits `max` display cells.
local function fit(path, max)
  if vim.api.nvim_strwidth(path) <= max then
    return path
  end
  return '…' .. path:sub(-(max - 1))
end

---A line builder: list of { text, hl? } chunks per line.
local function new_lines()
  local lines, marks, items = {}, {}, {}
  local b = {}
  function b.add(chunks, item)
    local text, col = '', 0
    for _, c in ipairs(chunks) do
      text = text .. c[1]
      if c[2] then
        table.insert(marks, { #lines, col, col + #c[1], c[2] })
      end
      col = col + #c[1]
    end
    table.insert(lines, text)
    items[#lines] = item
  end
  function b.flush(buf)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, m in ipairs(marks) do
      pcall(vim.api.nvim_buf_set_extmark, buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4] })
    end
    return items
  end
  return b
end

local function render_top()
  local buf = bufs.top
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local b = new_lines()
  local st = state()

  b.add({ { ' Context', 'Title' } })
  local tokens = tonumber(st.tokens_count) or 0
  b.add({ { ' ' .. fmt_tokens(tokens) .. ' tokens' } })
  local limit = context_limit()
  if limit and limit > 0 then
    b.add({ { string.format(' %d%% used', math.floor(tokens / limit * 100 + 0.5)) } })
  end
  b.add({ { string.format(' $%.2f spent', tonumber(st.cost) or 0) } })

  b.add({ { '' } })
  b.add({ { ' MCP', 'Title' } })
  if not data.mcp then
    b.add({ { ' loading…', 'Comment' } })
  elseif vim.tbl_isempty(data.mcp) then
    b.add({ { ' none configured', 'Comment' } })
  else
    local names = vim.tbl_keys(data.mcp)
    table.sort(names)
    for _, name in ipairs(names) do
      local s = data.mcp[name]
      local status = s.status or 'disconnected'
      local dot_hl = status == 'connected' and 'DiagnosticOk' or status == 'failed' and 'DiagnosticError' or 'Comment'
      local label = status:sub(1, 1):upper() .. status:sub(2):gsub('_', ' ')
      local name_txt = fit(name, WIDTH - 16)
      b.add({
        { ' ● ', dot_hl },
        { name_txt },
        { string.rep(' ', math.max(1, WIDTH - 5 - #name_txt - #label)) },
        { label, status == 'connected' and 'Comment' or dot_hl },
      }, { kind = 'mcp', name = name, status = status })
      if s.error and s.error ~= '' then
        local err = tostring(s.error):gsub('\n', ' ')
        b.add({ { '   ' .. fit(err, WIDTH - 4), 'DiagnosticError' } })
      end
    end
  end

  b.add({ { '' } })
  b.add({ { ' LSP', 'Title' } })
  local seen, names = {}, {}
  for _, client in ipairs(vim.lsp.get_clients()) do
    if not seen[client.name] then
      seen[client.name] = true
      table.insert(names, client.name)
    end
  end
  table.sort(names)
  if #names == 0 then
    b.add({ { ' none active', 'Comment' } })
  end
  for _, name in ipairs(names) do
    b.add({ { ' ● ', 'DiagnosticOk' }, { fit(name, WIDTH - 4) } })
  end

  rows.top = b.flush(buf)
end

local function render_files()
  local buf = bufs.files
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local b = new_lines()
  b.add({ { ' Modified Files', 'Title' } })
  if data.files_error then
    b.add({ { ' ' .. fit(data.files_error, WIDTH - 2), 'DiagnosticError' } })
  elseif not data.files then
    b.add({ { state().active_session and ' loading…' or ' no session', 'Comment' } })
  elseif #data.files == 0 then
    b.add({ { ' no changes', 'Comment' } })
  else
    for _, f in ipairs(data.files) do
      local stats = {}
      if (f.additions or 0) > 0 then
        table.insert(stats, { '+' .. f.additions, 'Added' })
      end
      if (f.deletions or 0) > 0 then
        if #stats > 0 then
          table.insert(stats, { ' ' })
        end
        table.insert(stats, { '-' .. f.deletions, 'Removed' })
      end
      local stats_w = 0
      for _, c in ipairs(stats) do
        stats_w = stats_w + #c[1]
      end
      local rel = vim.fn.fnamemodify(f.file, ':~:.')
      local name = fit(rel, WIDTH - 4 - stats_w)
      local name_hl = f.status == 'deleted' and 'Removed' or f.status == 'added' and 'Added' or nil
      local chunks = {
        { ' ' .. name, name_hl },
        { string.rep(' ', math.max(1, WIDTH - 2 - vim.api.nvim_strwidth(name) - stats_w)) },
      }
      vim.list_extend(chunks, stats)
      b.add(chunks, { kind = 'file', file = f })
    end
  end
  rows.files = b.flush(buf)
end

local function render()
  if is_open() then
    render_top()
    render_files()
  end
end

-- Data ---------------------------------------------------------------------

local function refresh_mcp()
  local conn = connection()
  if not conn or not is_open() then
    return
  end
  local u = util()
  conn.operations
    .list_mcp_servers(conn, location(), u.apply_path_map, u.apply_reverse_path_map)
    :and_then(function(list)
      vim.schedule(function()
        data.mcp = list or {}
        render()
      end)
    end)
    :catch(function() end)
end

local function refresh_files()
  local conn = connection()
  local session = state().active_session
  if not is_open() then
    return
  end
  if not conn or not session or not session.id then
    data.files, data.files_error = nil, nil
    render()
    return
  end
  if conn.protocol ~= 'v2' or not conn.operations.diff_session then
    data.files, data.files_error = nil, 'needs an opencode v2 server'
    render()
    return
  end
  generation = generation + 1
  local gen = generation
  conn.operations
    .diff_session(conn, session.id, nil, nil, util().apply_reverse_path_map)
    :and_then(function(files)
      vim.schedule(function()
        if gen ~= generation then
          return
        end
        table.sort(files, function(a, b)
          return a.file < b.file
        end)
        data.files, data.files_error = files, nil
        render()
      end)
    end)
    :catch(function(err)
      vim.schedule(function()
        if gen == generation then
          data.files, data.files_error = nil, tostring(err)
          render()
        end
      end)
    end)
end

local refresh_files_debounced = (function()
  local t = nil
  return function()
    if t then
      t:stop()
      t:close()
    end
    t = vim.uv.new_timer()
    t:start(300, 0, function()
      t:close()
      t = nil
      vim.schedule(refresh_files)
    end)
  end
end)()

local function on_state_change()
  vim.schedule(render)
end

local function on_session_change()
  data.files, data.files_error = nil, nil
  vim.schedule(function()
    render()
    refresh_files()
  end)
end

local subscribed = false
local function subscribe(on)
  local store = state().store
  if on == subscribed then
    return
  end
  subscribed = on
  local fn = on and store.subscribe or store.unsubscribe
  for _, key in ipairs({ 'tokens_count', 'cost', 'current_model' }) do
    fn(key, on_state_change)
  end
  fn('active_session', on_session_change)
end

local function start_polling()
  if timer then
    return
  end
  timer = vim.uv.new_timer()
  -- First tick soon (the server may still be starting), then every 15s
  timer:start(1000, MCP_POLL_MS, function()
    vim.schedule(refresh_mcp)
  end)
end

local function stop_polling()
  if timer then
    timer:stop()
    timer:close()
    timer = nil
  end
end

-- Windows ------------------------------------------------------------------

local function scratch(name)
  local buf = bufs[name]
  if buf and vim.api.nvim_buf_is_valid(buf) then
    return buf
  end
  buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'hide'
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = 'opencode_sidebar'
  bufs[name] = buf

  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buf = buf, silent = true, nowait = true, desc = desc })
  end
  map('<CR>', function()
    M.activate(name)
  end, 'Open file diff / toggle MCP connection')
  local close = function()
    require('opencode.api').close()
  end
  map('q', close, 'Close Opencode windows')
  if require('opencode.tui.keys').esc_closes() then
    map('<Esc>', close, 'Close Opencode windows')
  end
  return buf
end

local function set_win_opts(win, output_win)
  local wo = vim.wo[win]
  wo.number = false
  wo.relativenumber = false
  wo.signcolumn = 'no'
  wo.foldcolumn = '0'
  wo.statuscolumn = ''
  wo.wrap = false
  wo.cursorline = false
  wo.list = false
  wo.spell = false
  wo.winfixwidth = true
  wo.winfixbuf = true
  wo.winbar = ''
  if output_win and vim.api.nvim_win_is_valid(output_win) then
    wo.winhighlight = vim.wo[output_win].winhighlight
  end
end

--- Set the sidebar to WIDTH and the chat to `chat` columns. The difference is
--- traded with the code window left of the chat: resizing the chat itself
--- would only move columns between chat and sidebar.
local function apply_widths(output_win, chat)
  if sb and vim.api.nvim_win_is_valid(sb.top_win) then
    pcall(vim.api.nvim_win_set_width, sb.top_win, WIDTH)
  end
  if not (output_win and vim.api.nvim_win_is_valid(output_win)) then
    return
  end
  chat = math.max(MIN_CHAT_WIDTH, chat)
  local left = vim.api.nvim_win_call(output_win, function()
    return vim.fn.win_getid(vim.fn.winnr('h'))
  end)
  local delta = vim.api.nvim_win_get_width(output_win) - chat
  if delta == 0 then
    return
  end
  if left ~= 0 and left ~= output_win then
    pcall(vim.api.nvim_win_set_width, left, math.max(1, vim.api.nvim_win_get_width(left) + delta))
  else
    pcall(vim.api.nvim_win_set_width, output_win, chat)
  end
end

local function open()
  if is_open() or not enabled then
    return
  end
  local windows = panel_windows()
  if not windows then
    return
  end
  local output_win = windows.output_win
  local chat_width = vim.api.nvim_win_get_width(output_win)

  local top_win = vim.api.nvim_open_win(scratch('top'), false, { split = 'right', win = -1, width = WIDTH })
  local top_height = math.max(8, math.floor(vim.api.nvim_win_get_height(top_win) / 2))
  local files_win = vim.api.nvim_open_win(scratch('files'), false, { split = 'below', win = top_win })
  pcall(vim.api.nvim_win_set_height, top_win, top_height)
  set_win_opts(top_win, output_win)
  set_win_opts(files_win, output_win)

  sb = { top_win = top_win, files_win = files_win, output_win = output_win }
  -- Keep chat + sidebar at the panel's usual width
  apply_widths(output_win, chat_width - WIDTH - 1)
  subscribe(true)
  render()
  refresh_mcp()
  refresh_files()
  start_polling()
end

---@param restore_width? boolean give the sidebar's columns back to the chat
local function close(restore_width)
  stop_polling()
  subscribe(false)
  local cur = sb
  sb = nil
  if not cur then
    return
  end
  local out = cur.output_win
  local chat = vim.api.nvim_win_is_valid(out) and vim.api.nvim_win_get_width(out) or nil
  for _, win in ipairs({ cur.files_win, cur.top_win }) do
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
  if restore_width ~= false and chat then
    apply_widths(out, chat + WIDTH + 1)
  end
end

-- Public -------------------------------------------------------------------

--- <CR> inside the sidebar.
---@param name 'top'|'files'
function M.activate(name)
  local item = rows[name][vim.api.nvim_win_get_cursor(0)[1]]
  if not item then
    return
  end
  if item.kind == 'file' then
    local session = state().active_session
    if session and data.files then
      require('opencode.ui.session_diff').open(data.files, session, { file = item.file.file })
    end
  elseif item.kind == 'mcp' then
    local conn = connection()
    if not conn then
      return
    end
    local u = util()
    local connected = item.status == 'connected'
    vim.notify((connected and 'Disconnecting' or 'Connecting') .. ' MCP server: ' .. item.name)
    local op = connected and conn.operations.disconnect_mcp or conn.operations.connect_mcp
    op(conn, item.name, location(), u.apply_path_map):and_then(function()
      vim.schedule(refresh_mcp)
    end):catch(function(err)
      vim.schedule(function()
        vim.notify('MCP ' .. item.name .. ': ' .. tostring(err), vim.log.levels.ERROR)
        refresh_mcp()
      end)
    end)
  end
end

--- <C-x>b: show/hide only the sidebar.
function M.toggle()
  if is_open() then
    enabled = false
    close()
  elseif panel_windows() then
    enabled = true
    open()
  else
    enabled = not enabled
    vim.notify('Opencode sidebar ' .. (enabled and 'on' or 'off'))
  end
end

--- hooks.on_file_edited / on_done_thinking
function M.on_file_edited()
  refresh_files_debounced()
end

function M.on_done_thinking(session)
  local active = state().active_session
  if session and active and session.id ~= active.id then
    return
  end
  refresh_files_debounced()
  vim.schedule(render) -- tokens / cost
end

function M.setup()
  local ui = require('opencode.ui.ui')

  for _, fname in ipairs({ 'create_windows', 'restore_hidden_windows' }) do
    local orig = ui[fname]
    ui[fname] = function(...)
      local result = orig(...)
      vim.schedule(open)
      return result
    end
  end
  for _, fname in ipairs({ 'hide_visible_windows', 'teardown_visible_windows' }) do
    local orig = ui[fname]
    ui[fname] = function(...)
      -- Give the width back first: hiding stores the chat width as the ratio
      -- the panel reopens with
      close(true)
      return orig(...)
    end
  end

  local group = vim.api.nvim_create_augroup('opencode-tui-sidebar', { clear = true })
  -- A sidebar window closed by hand (:q): close its partner too
  vim.api.nvim_create_autocmd('WinClosed', {
    group = group,
    callback = function(ev)
      local win = tonumber(ev.match)
      if sb and (win == sb.top_win or win == sb.files_win) then
        vim.schedule(function()
          close(true)
        end)
      end
    end,
  })
  -- The plugin resets the chat width on resize; take the sidebar's share again
  vim.api.nvim_create_autocmd('VimResized', {
    group = group,
    callback = function()
      vim.schedule(function()
        local w = panel_windows()
        if is_open() and w then
          sb.output_win = w.output_win
          local ratio = require('opencode.config').ui.window_width
          apply_widths(w.output_win, math.floor(vim.o.columns * ratio) - WIDTH - 1)
        end
      end)
    end,
  })
  -- LSP list changes
  vim.api.nvim_create_autocmd({ 'LspAttach', 'LspDetach' }, {
    group = group,
    callback = function()
      vim.schedule(render)
    end,
  })
end

return M
