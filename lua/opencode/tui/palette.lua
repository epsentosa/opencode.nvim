-- <C-p> command palette for the opencode panel, a copy of the opencode TUI's
-- Ctrl+P "Search commands" dialog:
--
--   * borderless panel on a dimmed backdrop, "Search commands … esc" on top
--   * empty search: commands grouped under headers (Suggested, VCS, System,
--     Session, Prompt, Skills, Commands, Agent), key on the right in TUI
--     notation ("ctrl+x l")
--   * typing: flat fuzzy list, right column "Group · key"
--   * selected row: accent bar "┃" + highlighted row
--   * keys: <Up>/<Down>, <C-p>/<C-n>, <PageUp>/<PageDown>, <Home>/<End> move;
--     <CR> runs; <Esc>/<C-c> closes; mouse click runs, wheel scrolls
--
-- Picking an entry:
--   * command without arguments: runs it right away (e.g. Switch model)
--   * command that takes arguments (/review, user commands that do): puts
--     "/name " in the input window so the arguments can be typed, then Enter
-- Skills and user commands come from the plugin/server; built-in commands are
-- the catalog below. Keys come from opencode.tui.keys (same table that maps them).

local M = {}

local keys = require('opencode.tui.keys')
local features = require('opencode.tui.features')

local ns = vim.api.nvim_create_namespace('opencode-tui-palette')

-- Max width of the panel, like the TUI dialog
local WIDTH = 64
local PLACEHOLDER = 'Search commands'

local function valid(win)
  return type(win) == 'number' and vim.api.nvim_win_is_valid(win)
end

local function api(name, ...)
  local args = { ... }
  return function()
    require('opencode.api')[name](unpack(args))
  end
end

local function slash(cmd)
  return function()
    require('opencode.commands.slash').execute_builtin(cmd, {})
  end
end

local function sidebar()
  require('opencode.tui.sidebar').toggle()
end

-- Built-in entries in TUI order. `id` links an entry to its keys
-- (opencode.tui.keys); `args` = takes arguments (prefills "/name " instead);
-- `feature` = switch that hides it (opencode.tui.features); `cmd` = slash command
-- that hides it when the server doesn't support it.
local catalog = {
  { group = 'Suggested', title = 'Switch session', id = 'session.list', run = slash('/sessions') },
  { group = 'Suggested', title = 'Switch model', id = 'model.list', run = slash('/models') },

  { group = 'VCS', title = 'Open diff viewer', run = api('diff_open') },
  { group = 'VCS', title = 'Review changes', slash = '/review', args = true },

  { group = 'System', title = 'View status', id = 'status', run = sidebar, feature = 'sidebar' },
  { group = 'System', title = 'Toggle sidebar', id = 'sidebar.toggle', run = sidebar, feature = 'sidebar' },
  { group = 'System', title = 'Toggle tool output', run = api('toggle_tool_output') },
  { group = 'System', title = 'Toggle thinking', run = slash('/thinking') },
  { group = 'System', title = 'Redraw output', id = 'output.redraw' },
  { group = 'System', title = 'Reload configuration', run = api('reload_config'), feature = 'reload' },
  { group = 'System', title = 'Help', run = slash('/help') },
  { group = 'System', title = 'Toggle panel', id = 'panel.toggle', run = api('toggle') },
  { group = 'System', title = 'Close panel', id = 'panel.close', run = api('close') },

  { group = 'Session', title = 'New session', id = 'session.new', run = api('open_session_tab') },
  { group = 'Session', title = 'Switch session', id = 'session.list', run = slash('/sessions') },
  { group = 'Session', title = 'Rename session', run = slash('/rename') },
  { group = 'Session', title = 'Session timeline', id = 'session.timeline', run = slash('/timeline') },
  { group = 'Session', title = 'Undo message', id = 'session.undo', run = slash('/undo') },
  { group = 'Session', title = 'Redo message', id = 'session.redo', run = slash('/redo') },
  { group = 'Session', title = 'Ask a side question', slash = '/btw', args = true },
  { group = 'Session', title = 'Copy message', id = 'messages.copy' },
  { group = 'Session', title = 'Copy session transcript', run = api('copy_transcript'), feature = 'copy_session' },
  { group = 'Session', title = 'Copy session ID', run = api('copy_session_id'), feature = 'copy_session' },
  { group = 'Session', title = 'Find in session', id = 'session.find' },
  { group = 'Session', title = 'Fork session', run = slash('/fork') },
  { group = 'Session', title = 'Export session transcript', run = slash('/export') },
  { group = 'Session', title = 'Compact session', id = 'session.compact', run = slash('/compact') },
  { group = 'Session', title = 'Share session', run = slash('/share'), cmd = '/share' },
  { group = 'Session', title = 'Unshare session', run = slash('/unshare'), cmd = '/unshare' },
  {
    group = 'Session',
    title = 'Background running tools',
    id = 'session.background',
    run = api('background_tools'),
    feature = 'background',
  },
  { group = 'Session', title = 'Select child session', run = slash('/child-sessions') },
  { group = 'Session', title = 'Next tab', id = 'session.tab.next', run = api('next_session_tab') },
  { group = 'Session', title = 'Previous tab', id = 'session.tab.previous', run = api('prev_session_tab') },
  { group = 'Session', title = 'Close tab', id = 'session.tab.close' },
  { group = 'Session', title = 'Code references', run = slash('/references') },
  { group = 'Session', title = 'Create/update AGENTS.md', run = slash('/agents_init') },

  { group = 'Prompt', title = 'Queue prompt', id = 'prompt.queue', run = api('queue_input_prompt'), feature = 'queue' },
  {
    group = 'Prompt',
    title = 'Queued prompts',
    id = 'session.queued_prompts',
    run = api('queued_prompts'),
    feature = 'queue',
  },
  { group = 'Prompt', title = 'Prompt history', run = slash('/history') },
  { group = 'Prompt', title = 'Paste image', run = api('paste_image') },
  { group = 'Prompt', title = 'Clear mentioned files', run = slash('/clear_files') },
  { group = 'Prompt', title = 'Clear selections', run = slash('/clear_selections') },

  { group = 'Skills', title = 'Browse skills', run = slash('/skills') },

  { group = 'Commands', title = 'List user commands', run = slash('/command-list') },

  { group = 'Agent', title = 'Switch agent', id = 'agent.list', run = slash('/agent') },
  { group = 'Agent', title = 'Agent cycle', id = 'agent.cycle', run = api('switch_mode') },
  { group = 'Agent', title = 'Switch model', id = 'model.list', run = slash('/models') },
  {
    group = 'Agent',
    title = 'Model cycle',
    id = 'model.cycle_recent',
    run = api('next_recent_model'),
    feature = 'recent_models',
  },
  {
    group = 'Agent',
    title = 'Model cycle reverse',
    id = 'model.cycle_recent_reverse',
    run = api('prev_recent_model'),
    feature = 'recent_models',
  },
  { group = 'Agent', title = 'Variant cycle', id = 'variant.cycle', run = api('cycle_variant') },
  { group = 'Agent', title = 'Switch model variant', run = slash('/variant') },
  { group = 'Agent', title = 'MCP servers', run = slash('/mcp') },
}

local group_order = { 'Suggested', 'VCS', 'System', 'Session', 'Prompt', 'Skills', 'Commands', 'Agent' }

--- The <C-x> key's own function for entries without `run` (copy, find, close tab).
local function leader_fn(id)
  for _, k in ipairs(keys.leader) do
    if k[2] == id then
      return k[3]
    end
  end
end

--- First sentence of a description, single line.
local function short(desc)
  desc = vim.trim((desc or ''):gsub('%s+', ' '))
  return desc:match('^(.-%.)%s') or desc
end

--- Skill names: whatever isn't built-in, a registered or a user command.
local function skill_set(commands, user)
  local names = {}
  local builtin = require('opencode.commands.slash').get_builtin_command_definitions()
  local custom = require('opencode.services.slash_registry').list()
  user = type(user) == 'table' and user or {}
  for _, cmd in ipairs(commands or {}) do
    local name = cmd.slash_cmd and cmd.slash_cmd:sub(2)
    if name and not builtin[cmd.slash_cmd] and not custom[name] and not user[name] then
      names[cmd.slash_cmd] = true
    end
  end
  return names
end

--- Catalog + skills and user commands from the server, in display order.
local function build(result)
  local items = {}
  local is_supported = require('opencode.commands.slash').is_supported
  for _, e in ipairs(catalog) do
    if features.allows(e.feature) and (not e.cmd or is_supported(e.cmd)) then
      local it = vim.deepcopy(e)
      it.run = e.run or (e.id and leader_fn(e.id))
      it.keys = e.id and table.concat(keys.keys_for(e.id), ', ') or ''
      table.insert(items, it)
    end
  end

  local commands = result and result.commands
  if commands then
    local builtin = require('opencode.commands.slash').get_builtin_command_definitions()
    local skills = skill_set(commands, result.user)
    local extra, seen = {}, {}
    for _, cmd in ipairs(commands) do
      local name = cmd.slash_cmd
      if name and not builtin[name] and not seen[name] and not keys.slash[name:sub(2)] then
        seen[name] = true
        table.insert(extra, {
          group = skills[name] and 'Skills' or 'Commands',
          title = name:sub(2),
          desc = short(cmd.desc),
          slash = name,
          args = cmd.args == true,
          run = cmd.fn and function()
            cmd.fn({})
          end,
          keys = '',
        })
      end
    end
    table.sort(extra, function(a, b)
      return a.title < b.title
    end)
    vim.list_extend(items, extra)
  end

  local rank = {}
  for i, g in ipairs(group_order) do
    rank[g] = i
  end
  local order = {}
  for i, it in ipairs(items) do
    order[it] = i
  end
  table.sort(items, function(a, b)
    if a.group ~= b.group then
      return (rank[a.group] or 99) < (rank[b.group] or 99)
    end
    return order[a] < order[b]
  end)
  return items
end

-- Highlights ---------------------------------------------------------------

local function hl_get(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

local function blend(a, b, t)
  if not a or not b then
    return a or b
  end
  local function ch(c, s)
    return bit.band(bit.rshift(c, s), 0xff)
  end
  local function mix(s)
    return math.floor(ch(a, s) * (1 - t) + ch(b, s) * t + 0.5)
  end
  return mix(16) * 0x10000 + mix(8) * 0x100 + mix(0)
end

--- Colours from the colorscheme, laid out like the TUI's dialog.
local function set_highlights()
  local normal = hl_get('Normal')
  local bg = normal.bg or 0x1a1b26
  local fg = normal.fg or 0xc0caf5
  local dim = hl_get('Comment').fg or blend(fg, bg, 0.5)
  local accent = hl_get('DiagnosticHint').fg or hl_get('Special').fg or fg
  local match = hl_get('Special').fg or accent
  local panel = blend(bg, fg, 0.06)
  local sel = blend(bg, fg, 0.14)
  local set = vim.api.nvim_set_hl
  set(0, 'OpencodeTuiPaletteNormal', { fg = fg, bg = panel })
  set(0, 'OpencodeTuiPaletteDim', { fg = dim, bg = panel })
  set(0, 'OpencodeTuiPaletteHeader', { fg = dim, bg = panel, bold = true })
  set(0, 'OpencodeTuiPaletteBar', { fg = accent, bg = panel })
  set(0, 'OpencodeTuiPaletteSel', { fg = fg, bg = sel })
  set(0, 'OpencodeTuiPaletteSelDim', { fg = dim, bg = sel })
  set(0, 'OpencodeTuiPaletteMatch', { fg = match, bold = true })
  set(0, 'OpencodeTuiPaletteBackdrop', { bg = 0x000000 })
end

-- Window -------------------------------------------------------------------

local S -- state of the open palette

local function close()
  if not S then
    return
  end
  local s = S
  S = nil
  pcall(vim.api.nvim_del_augroup_by_id, s.group)
  vim.cmd.stopinsert()
  for _, win in ipairs({ s.prompt_win, s.list_win, s.frame_win, s.backdrop_win }) do
    if valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
  if valid(s.prev_win) then
    pcall(vim.api.nvim_set_current_win, s.prev_win)
  end
end

local function scratch()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  return buf
end

local function float(buf, cfg, hl, focus)
  cfg = vim.tbl_extend('force', { relative = 'editor', style = 'minimal', border = 'none', noautocmd = true }, cfg)
  local win = vim.api.nvim_open_win(buf, focus or false, cfg)
  vim.wo[win].winhighlight = 'Normal:' .. hl .. ',NormalFloat:' .. hl .. ',EndOfBuffer:' .. hl
  vim.wo[win].wrap = false
  return win
end

local function width_of(s)
  return vim.fn.strdisplaywidth(s)
end

--- Cut `s` to at most `w` display cells.
local function trunc(s, w)
  if width_of(s) <= w then
    return s
  end
  return vim.fn.strcharpart(s, 0, math.max(w - 1, 0)) .. '…'
end

--- Rows to show for the current query: headers + items, or a flat match list.
local function compute_rows(query)
  local rows = {}
  if query == '' then
    local last
    for _, it in ipairs(S.items) do
      if it.group ~= last then
        if last then
          table.insert(rows, { kind = 'blank' })
        end
        table.insert(rows, { kind = 'header', text = it.group })
        last = it.group
      end
      table.insert(rows, { kind = 'item', item = it })
    end
    return rows
  end
  -- Flat: Suggested entries are duplicates of other groups
  local pool = vim.tbl_filter(function(it)
    return it.group ~= 'Suggested'
  end, S.items)
  -- Plain dicts: items hold Lua functions, which can't cross into Vimscript
  local plain = {}
  for i, it in ipairs(pool) do
    plain[i] = { text = it.title, idx = i }
  end
  local res = vim.fn.matchfuzzypos(plain, query, { key = 'text' })
  for i, m in ipairs(res[1]) do
    table.insert(rows, { kind = 'item', item = pool[m.idx], pos = res[2][i] })
  end
  return rows
end

local function selectable(i)
  return S.rows[i] and S.rows[i].kind == 'item'
end

--- Draw the list buffer and the selection.
local function render()
  local w = S.list_w
  local content = w - 3 -- bar, space ... trailing space
  local lines, marks = {}, {}
  for i, row in ipairs(S.rows) do
    if row.kind == 'blank' then
      lines[i] = ''
    elseif row.kind == 'header' then
      lines[i] = '  ' .. row.text
      table.insert(marks, { i, 2, #lines[i], 'OpencodeTuiPaletteHeader' })
    else
      local it = row.item
      local right = it.keys
      if S.query ~= '' then
        right = it.keys ~= '' and (it.group .. ' · ' .. it.keys) or it.group
      end
      local title = it.title .. (it.args and ' …' or '')
      local avail = content - width_of(right) - (right ~= '' and 2 or 0)
      local left = trunc(title, avail)
      local desc = ''
      if it.desc and it.desc ~= '' and width_of(left) + 2 < avail then
        desc = ' ' .. trunc(it.desc, avail - width_of(left) - 1)
      end
      local pad = math.max(content - width_of(left) - width_of(desc) - width_of(right), 1)
      local line = '  ' .. left .. desc .. string.rep(' ', pad) .. right .. ' '
      lines[i] = line
      if desc ~= '' then
        table.insert(marks, { i, 2 + #left, 2 + #left + #desc, 'dim' })
      end
      if right ~= '' then
        local s = #line - 1 - #right
        table.insert(marks, { i, s, s + #right, 'dim' })
      end
      for _, p in ipairs(row.pos or {}) do
        if p < vim.fn.strchars(left) then
          local b = 2 + vim.str_byteindex(left, 'utf-32', p)
          local e = 2 + vim.str_byteindex(left, 'utf-32', p + 1)
          table.insert(marks, { i, b, e, 'OpencodeTuiPaletteMatch' })
        end
      end
    end
  end
  if #lines == 0 then
    lines = { '  No results found' }
    table.insert(marks, { 1, 2, #lines[1], 'OpencodeTuiPaletteDim' })
  end

  local buf = S.list_buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

  local sel = S.sel
  if sel then
    vim.api.nvim_buf_set_extmark(buf, ns, sel - 1, 0, {
      virt_text = { { '┃', 'OpencodeTuiPaletteBar' } },
      virt_text_pos = 'overlay',
      priority = 300,
    })
    vim.api.nvim_buf_set_extmark(buf, ns, sel - 1, 1, {
      end_col = #lines[sel],
      hl_group = 'OpencodeTuiPaletteSel',
      priority = 100,
    })
  end
  for _, m in ipairs(marks) do
    local group = m[4]
    if group == 'dim' then
      group = m[1] == sel and 'OpencodeTuiPaletteSelDim' or 'OpencodeTuiPaletteDim'
    end
    vim.api.nvim_buf_set_extmark(buf, ns, m[1] - 1, m[2], { end_col = m[3], hl_group = group, priority = 200 })
  end

  -- Keep the selection visible; show the group header above the first item
  if valid(S.list_win) and sel then
    vim.api.nvim_win_set_cursor(S.list_win, { sel, 0 })
    local first
    for i = 1, #S.rows do
      if selectable(i) then
        first = i
        break
      end
    end
    if sel == first then
      vim.api.nvim_win_call(S.list_win, function()
        vim.fn.winrestview({ topline = 1 })
      end)
    end
  end
end

local function first_item()
  for i = 1, #S.rows do
    if selectable(i) then
      return i
    end
  end
end

--- Move the selection by `delta` items (wraps around like the TUI).
local function move(delta)
  local items = {}
  for i = 1, #S.rows do
    if selectable(i) then
      table.insert(items, i)
    end
  end
  if #items == 0 then
    return
  end
  local idx = 1
  for k, i in ipairs(items) do
    if i == S.sel then
      idx = k
    end
  end
  if math.abs(delta) == 1 then
    idx = (idx - 1 + delta) % #items + 1
  else
    idx = math.max(1, math.min(#items, idx + delta))
  end
  S.sel = items[idx]
  render()
end

local function jump(to_end)
  local items = {}
  for i = 1, #S.rows do
    if selectable(i) then
      table.insert(items, i)
    end
  end
  S.sel = to_end and items[#items] or items[1]
  render()
end

--- Put "/name " in the input window, cursor at the end in insert mode.
local function prefill(text)
  local state = require('opencode.state')
  local input = require('opencode.ui.input_window')
  if not (state.windows and valid(state.windows.input_win)) then
    pcall(require('opencode.api').open_input)
  end
  vim.schedule(function()
    input.set_content(text)
    input.focus_input()
    local win = (state.windows or {}).input_win
    if valid(win) then
      vim.api.nvim_set_current_win(win)
      vim.api.nvim_win_set_cursor(win, { 1, #text })
      vim.cmd.startinsert({ bang = true })
    end
  end)
end

local function run(it)
  close()
  vim.schedule(function()
    if it.args and it.slash then
      return prefill(it.slash .. ' ')
    end
    if not it.run then
      return
    end
    local ok, err = pcall(it.run)
    if not ok then
      vim.notify('opencode ' .. it.title .. ': ' .. tostring(err), vim.log.levels.ERROR)
    end
  end)
end

local function confirm()
  local row = S and S.sel and S.rows[S.sel]
  if row and row.kind == 'item' then
    run(row.item)
  end
end

local function on_query()
  local line = vim.api.nvim_buf_get_lines(S.prompt_buf, 0, 1, false)[1] or ''
  S.query = vim.trim(line)
  vim.api.nvim_buf_clear_namespace(S.prompt_buf, ns, 0, -1)
  if line == '' then
    vim.api.nvim_buf_set_extmark(S.prompt_buf, ns, 0, 0, {
      virt_text = { { PLACEHOLDER, 'OpencodeTuiPaletteDim' } },
      virt_text_pos = 'overlay',
    })
  end
  vim.api.nvim_buf_set_extmark(S.prompt_buf, ns, 0, 0, {
    virt_text = { { 'esc', 'OpencodeTuiPaletteDim' } },
    virt_text_pos = 'right_align',
  })
  S.rows = compute_rows(S.query)
  S.sel = first_item()
  render()
end

local function on_mouse(action)
  local pos = vim.fn.getmousepos()
  if pos.winid ~= S.list_win then
    if action == 'click' and pos.winid ~= S.prompt_win and pos.winid ~= S.frame_win then
      close()
    end
    return
  end
  if action == 'click' then
    if selectable(pos.line) then
      S.sel = pos.line
      confirm()
    end
  else
    move(action == 'down' and 3 or -3)
  end
end

local function show(items)
  if S then
    close()
  end
  set_highlights()
  local cols, lines = vim.o.columns, vim.o.lines - vim.o.cmdheight
  local W = math.min(WIDTH, cols - 4)
  S = { items = items, query = '', prev_win = vim.api.nvim_get_current_win() }
  S.rows = compute_rows('')
  local list_h = math.max(1, math.min(#S.rows, math.floor(lines * 0.6)))
  local H = list_h + 4 -- padding, prompt, blank, list, padding
  local row = math.max(1, math.floor((lines - H) / 4))
  local col = math.floor((cols - W) / 2)

  local backdrop_buf = scratch()
  S.backdrop_win = float(
    backdrop_buf,
    { row = 0, col = 0, width = cols, height = lines, zindex = 60, focusable = false },
    'OpencodeTuiPaletteBackdrop'
  )
  vim.wo[S.backdrop_win].winblend = 45

  S.frame_win = float(
    scratch(),
    { row = row, col = col, width = W, height = H, zindex = 61, focusable = false },
    'OpencodeTuiPaletteNormal'
  )

  S.list_w = W - 2
  S.list_buf = scratch()
  S.list_win = float(
    S.list_buf,
    { row = row + 3, col = col + 1, width = S.list_w, height = list_h, zindex = 62, focusable = false },
    'OpencodeTuiPaletteNormal'
  )
  vim.wo[S.list_win].scrolloff = 1

  S.prompt_buf = scratch()
  vim.bo[S.prompt_buf].filetype = 'opencode_palette'
  S.prompt_win = float(
    S.prompt_buf,
    { row = row + 1, col = col + 3, width = W - 6, height = 1, zindex = 63 },
    'OpencodeTuiPaletteNormal',
    true
  )
  -- No completion popups in the search line
  pcall(function()
    require('cmp').setup.buffer({ enabled = false })
  end)

  local buf = S.prompt_buf
  local function map(lhs, fn)
    vim.keymap.set({ 'i', 'n' }, lhs, fn, { buf = buf, nowait = true, silent = true })
  end
  map('<Down>', function()
    move(1)
  end)
  map('<C-n>', function()
    move(1)
  end)
  map('<Up>', function()
    move(-1)
  end)
  map('<C-p>', function()
    move(-1)
  end)
  map('<PageDown>', function()
    move(math.max(list_h - 1, 2))
  end)
  map('<PageUp>', function()
    move(-math.max(list_h - 1, 2))
  end)
  map('<Home>', function()
    jump(false)
  end)
  map('<End>', function()
    jump(true)
  end)
  map('<CR>', confirm)
  map('<Esc>', close)
  map('<C-c>', close)
  map('<LeftMouse>', function()
    on_mouse('click')
  end)
  map('<ScrollWheelDown>', function()
    on_mouse('down')
  end)
  map('<ScrollWheelUp>', function()
    on_mouse('up')
  end)
  vim.keymap.set('n', 'q', close, { buf = buf, nowait = true, silent = true })
  vim.keymap.set('n', 'j', function()
    move(1)
  end, { buf = buf, nowait = true, silent = true })
  vim.keymap.set('n', 'k', function()
    move(-1)
  end, { buf = buf, nowait = true, silent = true })

  S.group = vim.api.nvim_create_augroup('opencode-tui-palette', { clear = true })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = S.group,
    buffer = buf,
    callback = on_query,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = S.group,
    buffer = buf,
    callback = function()
      vim.schedule(close)
    end,
  })
  vim.api.nvim_create_autocmd('VimResized', { group = S.group, callback = close })

  on_query()
  vim.cmd.startinsert()
end

--- Promise of { commands, user } from the plugin/server.
local function fetch()
  local Promise = require('opencode.promise')
  return Promise.async(function()
    local commands = require('opencode.commands.slash').get_commands():await()
    local ok, user = pcall(function()
      return require('opencode.config_file').get_user_commands(vim.fn.getcwd()):await()
    end)
    return { commands = commands, user = ok and user or nil }
  end)()
end

function M.open()
  vim.cmd.stopinsert()

  -- Skills/user commands come from the server; open with only the built-in
  -- ones if it doesn't answer quickly.
  local opened = false
  local function open_with(result)
    if opened then
      return
    end
    opened = true
    show(build(result))
  end

  local ok, promise = pcall(fetch)
  if not ok or not promise then
    return open_with(nil)
  end
  promise
    :and_then(function(result)
      vim.schedule(function()
        open_with(result)
      end)
    end)
    :catch(function()
      vim.schedule(function()
        open_with(nil)
      end)
    end)
  vim.defer_fn(function()
    open_with(nil)
  end, 1500)
end

return M
