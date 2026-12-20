-- Streamed (incremental) output must match a full render of the same session.
-- When it doesn't, the renderer's line records have drifted from the buffer:
-- text, headers and highlights land on the wrong lines until something
-- re-renders everything (e.g. scrolling to the top loads more history).
--
-- Replays every fixture with the opencode.tui output settings (tool/reasoning
-- output hidden, compact_assistant_headers = 'hidden'), with and without the
-- summary formatter wrapper.

local assert = require('luassert')
local config = require('opencode.config')
local helpers = require('tests.helpers')
local output_window = require('opencode.ui.output_window')
local replay = require('tests.manual.renderer_replay')
local state = require('opencode.state')
local ui = require('opencode.ui.ui')
local fixes = require('opencode.tui.fixes')

-- V1 fixtures whose full-session render can't reproduce the stream (removals,
-- pending permissions/questions and child sessions are event-only in V1).
local v1_stream_only = {
  ['tests/data/explore.json'] = true,
  ['tests/data/message-removal.json'] = true,
  ['tests/data/multiple-question-ask.json'] = true,
  ['tests/data/permission-ask-new.json'] = true,
  ['tests/data/permission-prompt.json'] = true,
  ['tests/data/question-ask-other.json'] = true,
  ['tests/data/question-ask.json'] = true,
  ['tests/data/question-multiple-choices.json'] = true,
  ['tests/data/question-multiple-other.json'] = true,
  ['tests/data/queue.json'] = true,
  ['tests/data/redo-all.json'] = true,
  ['tests/data/shifting-and-multiple-perms.json'] = true,
}

local function snapshot()
  local s = helpers.output_snapshot(state.windows.output_buf, output_window.namespace)
  return { lines = s.lines, extmarks = s.extmarks }
end

---Recorded ranges must lie inside the buffer.
local function check_render_state()
  local rs = require('opencode.ui.renderer.ctx').current().render_state
  local n = vim.api.nvim_buf_line_count(state.windows.output_buf)
  for id, p in pairs(rs._parts) do
    if p.line_start and p.line_end then
      assert.is_true(
        p.line_start >= 0 and p.line_end < n,
        ('part %s [%d,%d] outside buffer (%d lines)'):format(id, p.line_start, p.line_end, n)
      )
    end
  end
end

local function fixtures()
  local files = vim.fn.glob('tests/data/**/*.expected.json', false, true)
  table.sort(files)
  local out = {}
  for _, f in ipairs(files) do
    f = f:gsub('%.expected%.json$', '.json')
    if not v1_stream_only[f] then
      out[#out + 1] = f
    end
  end
  return out
end

---@param window? integer messages kept rendered (the lazy window); nil = all
local function streamed_matches_full(input_file, window)
  local ctx = require('opencode.ui.renderer.ctx')
  assert.is_true(replay.load_events(input_file))
  ctx.current().lazy_render_count = window
  if replay.events[1].type ~= 'replay.v2.message' and replay.events[1].protocol ~= 'v2' then
    replay.replay_all(0)
  else
    replay.reset()
    replay.replay_next(#replay.events)
  end
  assert.is_true(replay.wait_for_idle())
  if window then
    assert.equal(window, ctx.current().lazy_render_count)
  end
  check_render_state()
  -- No false positives: a healthy stream must not trigger a re-render
  assert.is_nil(fixes.find_drift(ctx.current(), state.windows.output_buf))
  local streamed = snapshot()

  -- Twice: the first switch of the active session can reset the renderer
  -- once more after it settles
  for _ = 1, 2 do
    ctx.current().lazy_render_count = window
    assert.is_true(replay.replay_full_session())
    assert.is_true(replay.wait_for_idle())
  end
  local full = snapshot()

  assert.same(full.lines, streamed.lines)
  assert.same(full.extmarks, streamed.extmarks)
end

describe('streamed output matches a full render (opencode.tui settings)', function()
  local saved

  before_each(function()
    saved = vim.deepcopy(config.ui.output)
    config.debug.show_ids = false
    config.ui.output.compact_assistant_headers = 'hidden'
    config.ui.output.tools.show_output = false
    config.ui.output.tools.show_reasoning_output = false
    helpers.replay_setup()
  end)

  after_each(function()
    helpers.restore_replay_environment()
    config.ui.output = saved
    ui.close_windows(state.windows)
  end)

  -- Wrappers can't be uninstalled, so plain runs first. window = 2 keeps
  -- only the last two messages rendered, so older ones are removed from the
  -- top while the session streams (like a long session in a real window).
  for _, wrapped in ipairs({ false, true }) do
    for _, window in ipairs({ false, 2 }) do
      for _, input_file in ipairs(fixtures()) do
        local label = (wrapped and 'wrapped' or 'plain') .. (window and ' window=' .. window or '')
        it(label .. ': ' .. input_file, function()
          if wrapped then
            -- opencode.tui.model only renames virt_text, it can't move lines
            require('opencode.tui.summary').setup()
          end
          streamed_matches_full(input_file, window or nil)
        end)
      end
    end
  end

  it('detects a drifted buffer and redraw() repairs it', function()
    local ctx = require('opencode.ui.renderer.ctx')
    assert.is_true(replay.load_events('tests/data/multiple-messages.json'))
    replay.replay_all(0)
    assert.is_true(replay.wait_for_idle())
    local buf = state.windows.output_buf
    local before = snapshot()
    assert.is_nil(fixes.find_drift(ctx.current(), buf))

    -- What a lost line shift looks like: everything below moves by one
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 3, 3, false, { 'stray line' })
    assert.is_not_nil(fixes.find_drift(ctx.current(), buf))

    fixes.redraw()
    assert.is_true(replay.wait_for_idle())
    assert.is_nil(fixes.find_drift(ctx.current(), buf))
    assert.same(before.lines, snapshot().lines)
  end)
end)
