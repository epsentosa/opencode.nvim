-- TUI-style keys for the opencode.nvim panel, shared by opencode.tui (which maps
-- them) and opencode.tui.palette (which shows them next to each command, in TUI
-- notation like "ctrl+x l").
--
-- <C-x> is the leader, like the opencode TUI's default `leader` (ctrl+x):
-- <C-x>l lists sessions, <C-x>m models, ... It's only mapped in the panel's
-- input/output windows, so <C-x> (decrement / insert completion) still works in
-- every other buffer. (A terminal multiplexer using ctrl+x as its own prefix
-- would swallow it.)

local M = {}

local function api(name, ...)
  local args = { ... }
  return function()
    require('opencode.api')[name](unpack(args))
  end
end

local function sidebar()
  require('opencode.tui.sidebar').toggle()
end

--- Re-render the output (fixes text/highlights drawn on the wrong lines).
local function redraw()
  require('opencode.tui.fixes').redraw()
end

local function valid(win)
  return type(win) == 'number' and vim.api.nvim_win_is_valid(win)
end

--- Find in session: jump to the output window and start a / search.
local function find()
  local win = (require('opencode.state').windows or {}).output_win
  if not valid(win) then
    return
  end
  vim.cmd.stopinsert()
  vim.api.nvim_set_current_win(win)
  vim.schedule(function()
    vim.api.nvim_feedkeys('/', 'n', false)
  end)
end

--- Copy message: the one under the cursor in the output window, else the last
--- one. A prompt you wrote goes through the plugin's copy_message; an
--- assistant reply is copied from its text parts.
local function copy()
  local state = require('opencode.state')
  local windows = state.windows or {}
  local buf, win = windows.output_buf, windows.output_win
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then
    return vim.notify('No opencode output to copy', vim.log.levels.WARN)
  end
  local rs = require('opencode.ui.renderer.ctx').current().render_state
  local line = vim.api.nvim_get_current_win() == win and vim.api.nvim_win_get_cursor(win)[1]
    or vim.api.nvim_buf_line_count(buf)
  local msg
  for l = line, 1, -1 do
    local data = rs:get_message_at_line(l)
    if data and data.message then
      msg = data.message
      break
    end
  end
  if not msg then
    return vim.notify('No message to copy', vim.log.levels.WARN)
  end
  local role = msg.kind or msg.role or (msg.info and msg.info.role)
  if role == 'user' then
    return require('opencode.api').copy_message(msg.id)
  end
  local parts = {}
  for _, p in pairs(rs._parts or {}) do
    local c = p.part or {}
    local kind = c.kind or c.type
    if p.message_id == msg.id and kind == 'text' and not c.synthetic and type(c.text) == 'string' then
      table.insert(parts, { line = p.line_start or 0, text = c.text })
    end
  end
  table.sort(parts, function(a, b)
    return a.line < b.line
  end)
  local text = vim.trim(table.concat(
    vim.tbl_map(function(p)
      return p.text
    end, parts),
    '\n\n'
  ))
  if text == '' then
    return vim.notify('No message text to copy', vim.log.levels.WARN)
  end
  vim.fn.setreg('+', text)
  vim.notify('Copied message to clipboard')
end

-- <C-x> + key. `id` links the key to a palette entry (opencode.tui.palette).
M.leader = {
  { 'l', 'session.list', api('select_session'), 'Switch session' },
  -- New session in a new tab (open_input_new_session would replace the current tab's session)
  { 'n', 'session.new', api('open_session_tab'), 'New session' },
  { 'm', 'model.list', api('configure_provider'), 'Switch model' },
  { 'a', 'agent.list', api('select_agent'), 'Switch agent' },
  { 'b', 'sidebar.toggle', sidebar, 'Toggle sidebar' },
  { 's', 'status', sidebar, 'View status' },
  { 'g', 'session.timeline', api('timeline'), 'Session timeline' },
  { 'c', 'session.compact', api('compact_session'), 'Compact session' },
  { 'u', 'session.undo', api('undo'), 'Undo message' },
  { 'r', 'session.redo', api('redo'), 'Redo message' },
  { 'y', 'messages.copy', copy, 'Copy message' },
  { 'w', 'session.tab.close', api('close_session_tab'), 'Close tab' },
  { 'q', 'panel.close', api('close'), 'Close panel' },
  { 'f', 'session.find', find, 'Find in session' },
  { 'R', 'output.redraw', redraw, 'Redraw output' },
  { '<Left>', 'pane.focus', api('toggle_pane'), 'Focus other pane' },
  { '<Right>', 'pane.focus', api('toggle_pane'), 'Focus other pane' },
}
for i = 1, 10 do
  local key = tostring(i % 10)
  table.insert(M.leader, { key, 'session.tab.' .. i, api('select_session_tab', i), 'Session tab ' .. i })
end

-- Slash commands the opencode TUI has that need these TUI-only helpers;
-- registered by opencode.tui. The palette already lists them under their own
-- titles, so it skips these names. Typed from the input window, /copy takes the
-- last message (the cursor isn't in the output).
M.slash = {
  copy = { desc = 'Copy the message under the cursor, else the last one', fn = copy },
  find = { desc = 'Find in session (/ search in the output)', fn = find },
  status = { desc = 'View status (toggle sidebar)', fn = sidebar },
}

-- Other panel keys, mapped by opencode.tui; listed here so the palette can show
-- them. panel.toggle is whatever the user mapped to "toggle" (editor keymap).
M.other = {
  ['agent.cycle'] = { '<S-Tab>' },
  ['variant.cycle'] = { '<C-t>' },
  ['session.tab.next'] = { '<C-]>' },
  ['session.tab.previous'] = { '<C-[>' },
  ['panel.close'] = { '<Esc>' },
}

--- Whether normal-mode <Esc> closes the panel. Off when the user disables the
--- plugin's <esc> close key (keymap.output_window/input_window ['<esc>'] = false);
--- opencode.tui's own <Esc> maps (panel, sidebar) follow that choice.
function M.esc_closes()
  local keymap = require('opencode.config').values.keymap or {}
  for _, group in ipairs({ 'output_window', 'input_window' }) do
    for lhs, def in pairs(keymap[group] or {}) do
      if lhs:lower() == '<esc>' and def == false then
        return false
      end
    end
  end
  return true
end

--- Plugin keymap entries for the <C-x> keys, in the given modes.
function M.panel_keymaps(modes)
  local maps = {}
  for _, k in ipairs(M.leader) do
    maps['<C-x>' .. k[1]] = { k[3], mode = modes, desc = k[4] }
  end
  return maps
end

--- Vim key notation -> TUI notation: "<C-x>l" -> "ctrl+x l", "<S-Tab>" -> "shift+tab".
function M.tui(lhs)
  local mods = { C = 'ctrl', S = 'shift', M = 'alt', A = 'alt', D = 'super' }
  local names = { cr = 'enter', esc = 'esc', bs = 'backspace' }
  local out = {}
  for token in lhs:gmatch('<[^>]+>[^<]*') do
    local special, rest = token:match('^<([^>]+)>(.*)$')
    local parts = vim.split(special, '-', { plain = true })
    local key = table.remove(parts):lower()
    local chord = {}
    for _, m in ipairs(parts) do
      table.insert(chord, mods[m:upper()] or m:lower())
    end
    table.insert(chord, names[key] or key)
    table.insert(out, table.concat(chord, '+'))
    if rest ~= '' then
      table.insert(out, rest)
    end
  end
  if #out == 0 then
    return lhs
  end
  return table.concat(out, ' ')
end

--- TUI-notation keys for a palette id, e.g. "session.list" -> { "ctrl+x l" }.
function M.keys_for(id)
  local keys = {}
  for _, k in ipairs(M.leader) do
    if k[2] == id then
      table.insert(keys, M.tui('<C-x>' .. k[1]))
    end
  end
  local other = M.other[id] or {}
  if id == 'panel.toggle' then
    local lhs = require('opencode.config').get_key_for_function('editor', 'toggle')
    other = lhs and { lhs } or {}
  elseif id == 'panel.close' and not M.esc_closes() then
    other = {}
  end
  for _, lhs in ipairs(other) do
    table.insert(keys, M.tui(lhs))
  end
  return keys
end

return M
