local assert = require('luassert')
local stub = require('luassert.stub')
local Promise = require('opencode.promise')
local state = require('opencode.state')
local config = require('opencode.config')
local runtime = require('opencode.services.session_runtime')
local ui = require('opencode.ui.ui')
local support = require('tests.unit.services_spec_support')

describe('deleting sessions shown in panel tabs', function()
  local saved, original_config, stubs, connection, deleted, known

  before_each(function()
    saved = vim.deepcopy(state.store.state())
    original_config = vim.deepcopy(config.values)
    config.values.ui.restore_tabs_on_startup = false
    config.values.ui.hide_single_tab = true
    state.session_tabs.reset()
    state.ui.set_windows(nil)
    state.session.clear_active()
    connection = support.mock_connection()
    deleted = {}
    connection.operations.delete_session = function(_, id)
      deleted[#deleted + 1] = id
      return Promise.new():resolve(true)
    end
    known = {}
    stubs = {
      stub(require('opencode.server_job'), 'ensure_server').invokes(function()
        return Promise.new():resolve(connection)
      end),
      stub(require('opencode.services.agent_model'), 'ensure_current_mode').invokes(function()
        return Promise.new():resolve(true)
      end),
      stub(require('opencode.services.agent_model'), 'sync_from_server'),
      stub(runtime, 'list_sessions_by_scope').invokes(function()
        return Promise.new():resolve(known)
      end),
    }
  end)

  after_each(function()
    vim.wait(20)
    ui.teardown_visible_windows(state.windows)
    for _, replacement in ipairs(stubs) do
      replacement:revert()
    end
    config.values = original_config
    state.session_tabs.reset()
    for key in pairs(state.store.state()) do
      state.store.set_raw(key, nil)
    end
    for key, value in pairs(saved) do
      state.store.set_raw(key, value)
    end
  end)

  ---@param ids string[]
  ---@param active string
  local function open_tabs(ids, active)
    for index, id in ipairs(ids) do
      local session = { id = id, title = id, time = { updated = 1 } }
      known[#known + 1] = session
      if index == 1 then
        state.session_tabs.ensure_current()
        state.session.set_active(session)
        runtime.open({ focus = 'input', new_session = false }):wait()
      else
        runtime.open_session_in_tab(session):wait()
      end
    end
    runtime.switch_session_tab(state.session_tabs.owner_of(active).id):wait()
  end

  local function delete(...)
    runtime
      .delete_sessions(vim.tbl_map(function(id)
        return { id = id }
      end, { ... }))
      :wait()
  end

  local function tab_sessions()
    return vim.tbl_map(function(tab)
      return tab.active_session and tab.active_session.id or 'draft'
    end, state.session_tabs.list())
  end

  local function assert_strip(visible)
    assert.is_true(vim.wait(1000, function()
      local win = state.windows and state.windows.tab_strip_win
      return (win ~= nil and vim.api.nvim_win_is_valid(win)) == visible
    end, 10))
  end

  local function assert_panel_open()
    assert.is_true(state.ui.is_visible())
    assert.is_true(vim.api.nvim_win_is_valid(state.windows.input_win))
    assert.is_true(vim.api.nvim_win_is_valid(state.windows.output_win))
  end

  it('hands the panel to the next tab', function()
    open_tabs({ 'one', 'two', 'three' }, 'two')
    delete('two')

    assert.same({ 'two' }, deleted)
    assert.same({ 'one', 'three' }, tab_sessions())
    assert.equals('three', state.active_session.id)
    assert_panel_open()
    assert_strip(true)
  end)

  it('hands the panel to the previous tab when the last one goes, hiding the strip', function()
    open_tabs({ 'one', 'two' }, 'two')
    assert_strip(true)
    delete('two')

    assert.same({ 'one' }, tab_sessions())
    assert.equals('one', state.active_session.id)
    assert_panel_open()
    assert_strip(false)
  end)

  it('keeps the panel open on an empty draft when the only tab goes', function()
    open_tabs({ 'one' }, 'one')
    known[#known + 1] = { id = 'history', title = 'history', time = { updated = 1 } }
    local create = stub(connection.operations, 'create_session')
    stubs[#stubs + 1] = create
    delete('one')

    assert.same({ 'draft' }, tab_sessions())
    assert.is_nil(state.active_session)
    assert.stub(create).was_not_called()
    assert_panel_open()
    assert.equals(state.windows.input_win, vim.api.nvim_get_current_win())
    assert_strip(false)

    runtime.open_session_tab():wait()
    assert.same({ 'draft', 'draft' }, tab_sessions())
    assert_panel_open()
    assert_strip(true)
  end)

  it('skips neighbours that are deleted too', function()
    open_tabs({ 'one', 'two', 'three' }, 'two')
    delete('two', 'three')

    assert.same({ 'one' }, tab_sessions())
    assert.equals('one', state.active_session.id)
    assert_panel_open()
    assert_strip(false)
  end)

  it('leaves one draft when every open tab is deleted', function()
    open_tabs({ 'one', 'two' }, 'one')
    delete('one', 'two')

    assert.same({ 'draft' }, tab_sessions())
    assert_panel_open()
    assert_strip(false)
  end)

  it('closes tabs showing a descendant of the deleted session', function()
    open_tabs({ 'root', 'child', 'other' }, 'child')
    known[2].parentID = 'root'
    delete('root')

    assert.same({ 'other' }, tab_sessions())
    assert.equals('other', state.active_session.id)
    assert_panel_open()
  end)

  it('closes a background tab without touching the current one', function()
    open_tabs({ 'one', 'two' }, 'one')
    local windows = state.windows
    local left = false
    runtime
      .delete_sessions({ { id = 'two' } }, {
        before_leave = function()
          left = true
        end,
      })
      :wait()

    assert.is_false(left)
    assert.same({ 'one' }, tab_sessions())
    assert.equals(windows.output_win, state.windows.output_win)
    assert_strip(false)
  end)

  it('moves to the next tab when closing the current one', function()
    open_tabs({ 'one', 'two', 'three' }, 'two')
    assert.is_true(runtime.close_session_tab())

    assert.same({ 'one', 'three' }, tab_sessions())
    assert.equals('three', state.active_session.id)
  end)
end)
