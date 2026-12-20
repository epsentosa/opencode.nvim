-- TUI-style compact output for opencode.nvim.
--
-- While tool output / reasoning output are hidden (config.ui.output.tools.
-- show_output / show_reasoning_output = false), tool calls, thoughts and patches
-- are not rendered where they happen. Instead the next assistant text starts
-- with one summary line such as "+ 1 edit, 2 thoughts, 1 read", like the
-- opencode TUI. <CR> / za on that line expands the steps right below it
-- ("- ..."), pressing it again collapses them.
-- "Toggle tool output" / "Toggle thinking" in the <C-p> palette still switch to the
-- plugin's full step-by-step view.
--
-- Implemented by wrapping formatter.format_part (the renderer calls it through
-- the module table), so the plugin itself is untouched.

local M = {}

-- Tool name -> summary category (singular, plural)
local categories = {
  bash = { 'command', 'commands' },
  read = { 'read', 'reads' },
  edit = { 'edit', 'edits' },
  write = { 'edit', 'edits' },
  apply_patch = { 'edit', 'edits' },
  patch = { 'edit', 'edits' },
  multiedit = { 'edit', 'edits' },
  task = { 'agent', 'agents' },
}
local thought = { 'thought', 'thoughts' }
local tool = { 'tool', 'tools' }

-- Tools that need user interaction stay visible
local always_show = { question = true }

-- text part id -> true when its steps are expanded
local expanded = {}
-- text part id -> true when it carries a summary line (its first line)
local summarized = {}

local function tools_cfg()
  return require('opencode.config').ui.output.tools
end

---@return table|nil category when the part is hidden
local function hidden_category(part)
  local cfg = tools_cfg()
  if part.kind == 'reasoning' then
    return not cfg.show_reasoning_output and thought or nil
  end
  if part.kind == 'tool' and not always_show[part.name] then
    return not cfg.show_output and (categories[part.name] or tool) or nil
  end
  if part.kind == 'patch' and part.hash then
    return not cfg.show_output and categories.patch or nil
  end
end

local function is_text(part)
  return part.kind == 'text' and part.text and vim.trim(part.text) ~= ''
end

local function current_ctx()
  local ok, contexts = pcall(require, 'opencode.ui.renderer.ctx')
  return ok and contexts.current() or nil
end

--- Hidden parts between the previous text / user message and `part`.
---@return { part: table, message: table, cat: table }[]
local function steps_before(part, message)
  local ctx = current_ctx()
  local entries = ctx and ctx.entries
  if not entries then
    return {}
  end

  local msg_idx
  for i = #entries, 1, -1 do
    if entries[i].id == message.id then
      msg_idx = i
      break
    end
  end
  if not msg_idx then
    return {}
  end

  local steps = {}
  local started = false
  for i = msg_idx, 1, -1 do
    local entry = entries[i]
    if entry.kind ~= 'assistant' then
      break
    end
    local content = entry.content or {}
    for j = #content, 1, -1 do
      local p = content[j]
      if i == msg_idx and not started then
        if p == part or (p.id and p.id == part.id) then
          started = true
        end
      elseif is_text(p) then
        goto done
      else
        local cat = hidden_category(p)
        if cat then
          table.insert(steps, 1, { part = p, message = entry, cat = cat })
        end
      end
    end
    started = true
  end
  ::done::
  return steps
end

local function summary_text(steps)
  local counts, order = {}, {}
  for _, s in ipairs(steps) do
    local key = s.cat[1]
    if not counts[key] then
      counts[key] = { n = 0, cat = s.cat }
      table.insert(order, key)
    end
    counts[key].n = counts[key].n + 1
  end
  local chunks = {}
  for _, key in ipairs(order) do
    local c = counts[key]
    table.insert(chunks, string.format('%d %s', c.n, c.n == 1 and c.cat[1] or c.cat[2]))
  end
  return table.concat(chunks, ', ')
end

--- Append `src` to `dst`, shifting all line references.
local function append_output(dst, src)
  local off = #dst.lines
  for _, l in ipairs(src.lines) do
    table.insert(dst.lines, l)
  end
  for idx, marks in pairs(src.extmarks or {}) do
    dst.extmarks[idx + off] = dst.extmarks[idx + off] or {}
    vim.list_extend(dst.extmarks[idx + off], marks)
  end
  for _, r in ipairs(src.fold_ranges or {}) do
    table.insert(dst.fold_ranges, { from = r.from + off, to = r.to + off })
  end
  for _, a in ipairs(src.actions or {}) do
    a = vim.deepcopy(a)
    if a.display_line then
      a.display_line = a.display_line + off
    end
    if a.range then
      a.range = { from = a.range.from + off, to = a.range.to + off }
    end
    table.insert(dst.actions, a)
  end
  for _, t in ipairs(src.targets or {}) do
    t = vim.deepcopy(t)
    if t.range and t.range.line then
      t.range.line = t.range.line + off
    end
    table.insert(dst.targets, t)
  end
end

--- 1-based rows of summary lines in the output buffer (text + our highlight,
--- so tool/diff lines that happen to look like "+ 1 x" are ignored).
local function summary_rows(buf)
  local ns = require('opencode.ui.output_window').namespace
  local rows = {}
  for i, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    if l:match('^[%+%-] %d+ %a') then
      local marks = vim.api.nvim_buf_get_extmarks(buf, ns, { i - 1, 0 }, { i - 1, -1 }, { details = true })
      for _, m in ipairs(marks) do
        if m[4].line_hl_group == 'OpencodeHint' then
          table.insert(rows, i)
          break
        end
      end
    end
  end
  return rows
end

--- Ids of summarized text parts, in render (entries) order.
local function summarized_ids(ctx)
  local ids = {}
  for _, entry in ipairs(ctx.entries) do
    if entry.kind == 'assistant' then
      for _, p in ipairs(entry.content or {}) do
        if p.id and summarized[p.id] and is_text(p) then
          table.insert(ids, p.id)
        end
      end
    end
  end
  return ids
end

--- Toggle the summary under the cursor. Returns false when the cursor is not
--- on a summary line.
---@return boolean
function M.toggle_at_cursor()
  local ctx = current_ctx()
  if not ctx or not ctx.entries then
    return false
  end
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local row = vim.api.nvim_win_get_cursor(win)[1]

  -- The plugin's line -> part lookup goes stale while a session streams, so
  -- match by order instead: the k-th summary line from the bottom of the
  -- buffer belongs to the k-th summarized text part from the end.
  local rows = summary_rows(buf)
  local k
  for i = #rows, 1, -1 do
    if rows[i] == row then
      k = #rows - i + 1
      break
    end
  end
  if not k then
    return false
  end
  local ids = summarized_ids(ctx)
  local id = ids[#ids - k + 1]
  if not id then
    return false
  end

  expanded[id] = not expanded[id] or nil
  require('opencode.ui.ui').render_output_from_cache()
  -- Keep the cursor on the same summary line
  vim.schedule(function()
    if not vim.api.nvim_win_is_valid(win) then
      return
    end
    local new_rows = summary_rows(vim.api.nvim_win_get_buf(win))
    local r = new_rows[#new_rows - k + 1]
    if r then
      pcall(vim.api.nvim_win_set_cursor, win, { r, 0 })
    end
  end)
  return true
end

function M.setup()
  local formatter = require('opencode.ui.formatter')
  if formatter._tui_summary then
    return
  end
  formatter._tui_summary = true

  local Output = require('opencode.ui.output')
  local format_part = formatter.format_part

  formatter.format_part = function(part, message, is_last_part, context)
    if not (message and message.kind == 'assistant' and part) then
      return format_part(part, message, is_last_part, context)
    end

    -- Hidden step: render nothing here (keep a message-level error visible)
    if hidden_category(part) then
      local output = Output.new()
      if is_last_part and message.error then
        local err = message.error.message or message.error.type or vim.inspect(message.error)
        formatter._format_callout(output, 'ERROR', err)
        output:add_empty_line()
      end
      return output
    end

    if not is_text(part) then
      return format_part(part, message, is_last_part, context)
    end

    local ok, steps = pcall(steps_before, part, message)
    if not ok or #steps == 0 then
      summarized[part.id] = nil
      return format_part(part, message, is_last_part, context)
    end

    -- Summary line (+ collapsed / - expanded), optional steps, then the text
    summarized[part.id] = true
    local open = expanded[part.id]
    local output = Output.new()
    output:add_line((open and '- ' or '+ ') .. summary_text(steps))
    output:add_extmark(0, { line_hl_group = 'OpencodeHint', priority = 5 })
    output:add_empty_line()
    if open then
      for _, s in ipairs(steps) do
        local okp, sub = pcall(format_part, s.part, s.message, false, context)
        if okp and sub then
          append_output(output, sub)
        end
      end
    end
    append_output(output, format_part(part, message, is_last_part, context))
    return output
  end
end

return M
