-- Workarounds for renderer issues seen with the opencode.tui output settings.
--
--   * drift: while a session streams, the renderer updates the output buffer
--     part by part and records which lines each message/part owns. When those
--     records stop matching the buffer, later updates write text, headers and
--     highlights onto the wrong lines (empty repeated headers, a code-block
--     background running to the end of the buffer, ...) until something
--     re-renders everything, e.g. scrolling to the top to load more history.
--     After every streamed update (debounced) the buffer is compared with the
--     renderer's own cached output for each part; on a mismatch the output is
--     re-rendered from cache, keeping the view where it was.
--   * hints out of range: the "⋮ [R]evert [C]opy [F]ork" hint can be asked for
--     on a line past the end of the buffer ("Invalid 'line': out of range").
--     Such hints are skipped and the output re-rendered.
--   * the "multiple inputs delivered in one execution" warning (a prompt sent
--     while the agent is working is merged into the running turn and still
--     delivered) goes to the log file only.
--   * treesitter markdown highlighting in opencode buffers, which
--     render-markdown needs for inline concealing (**bold**, `code`).

local M = {}

local CHECK_DELAY_MS = 300
local RESYNC_INTERVAL_MS = 2000

local last_resync = 0
M.stats = { checks = 0, drifts = 0, resyncs = 0, last_drift = nil }

local function output()
  local w = require('opencode.state').windows
  if w and w.output_buf and vim.api.nvim_buf_is_valid(w.output_buf) then
    return w.output_buf, w.output_win
  end
end

---First place where the buffer no longer matches the renderer's records.
---@param ctx RendererCtx
---@param buf integer
---@return string|nil reason
function M.find_drift(ctx, buf)
  local n = vim.api.nvim_buf_line_count(buf)
  local function check(kind, records, formatted)
    for id, rec in pairs(records) do
      local out = formatted[id]
      if rec.line_start and rec.line_end and out and out.lines then
        local want = out.lines
        local count = rec.line_end - rec.line_start + 1
        if count ~= #want then
          return ('%s %s: records %d lines, output has %d'):format(kind, id, count, #want)
        end
        if count > 0 then
          if rec.line_start < 0 or rec.line_end >= n then
            return ('%s %s: [%d,%d] outside buffer (%d lines)'):format(kind, id, rec.line_start, rec.line_end, n)
          end
          local got = vim.api.nvim_buf_get_lines(buf, rec.line_start, rec.line_end + 1, false)
          for i = 1, count do
            if got[i] ~= want[i] then
              return ('%s %s: line %d differs'):format(kind, id, rec.line_start + i - 1)
            end
          end
        end
      end
    end
  end
  return check('part', ctx.render_state._parts, ctx.formatted_parts)
    or check('message', ctx.render_state._messages, ctx.formatted_messages)
end

---Re-render the output from cache, keeping the view: at the bottom when it
---was following the stream, else on the same message.
function M.redraw()
  local buf, win = output()
  if not buf then
    return
  end
  local renderer = require('opencode.ui.renderer')
  local follow = true
  if win and vim.api.nvim_win_is_valid(win) then
    follow = vim.fn.line('w$', win) >= vim.api.nvim_buf_line_count(buf) - 1
  end
  local anchor = not follow and renderer.capture_top_anchor() or nil
  renderer.render_from_cache(nil, { scroll_to_bottom = follow })
  if anchor then
    renderer.restore_top_anchor(anchor)
  end
end

local function resync(reason)
  local now = vim.uv.now()
  if now - last_resync < RESYNC_INTERVAL_MS then
    return
  end
  last_resync = now
  M.stats.resyncs = M.stats.resyncs + 1
  pcall(require('opencode.log').debug, 'opencode.tui: output drifted (%s), re-rendering', reason)
  M.redraw()
end

---Compare buffer and records once the renderer is idle; re-render on drift.
function M.check()
  local ctx = require('opencode.ui.renderer.ctx').current()
  local buf = output()
  if not buf or ctx.bulk_mode or ctx.flush_scheduled then
    return
  end
  M.stats.checks = M.stats.checks + 1
  local reason = M.find_drift(ctx, buf)
  if reason then
    M.stats.drifts = M.stats.drifts + 1
    M.stats.last_drift = reason
    resync(reason)
  end
end

local function setup_drift_check()
  local flush = require('opencode.ui.renderer.flush')
  local timer = vim.uv.new_timer()
  local orig = flush.flush
  flush.flush = function(...)
    local result = orig(...)
    timer:start(CHECK_DELAY_MS, 0, function()
      vim.schedule(M.check)
    end)
    return result
  end
end

local function setup_hint_guard()
  local ca = require('opencode.ui.contextual_actions')
  local show = ca.show_contextual_actions_menu
  ca.show_contextual_actions_menu = function(buf, actions)
    if actions and vim.api.nvim_buf_is_valid(buf) then
      local n = vim.api.nvim_buf_line_count(buf)
      local valid = vim.tbl_filter(function(a)
        return not a.display_line or (a.display_line >= 0 and a.display_line < n)
      end, actions)
      if #valid < #actions then
        actions = valid
        vim.schedule(function()
          resync('contextual action past end of buffer')
        end)
      end
    end
    return show(buf, actions)
  end
end

local function setup_quiet_merge_warning()
  local log = require('opencode.log')
  local notify = log.notify
  log.notify = function(msg, level)
    if type(msg) == 'string' and msg:find('multiple inputs delivered in one execution', 1, true) then
      pcall(log.warn, '%s', msg)
      return
    end
    return notify(msg, level)
  end
end

local function setup_markdown_treesitter()
  vim.api.nvim_create_autocmd('FileType', {
    group = vim.api.nvim_create_augroup('opencode-tui-markdown', { clear = true }),
    pattern = { 'opencode_output', 'opencode' },
    callback = function(ev)
      pcall(vim.treesitter.start, ev.buf, 'markdown')
    end,
  })
end

function M.setup()
  setup_drift_check()
  setup_hint_guard()
  setup_quiet_merge_warning()
  setup_markdown_treesitter()
end

return M
