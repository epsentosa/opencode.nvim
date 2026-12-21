local assert = require('luassert')
local stub = require('luassert.stub')

describe('opencode.tui features', function()
  local config = require('opencode.config')
  local features = require('opencode.tui.features')
  local keys = require('opencode.tui.keys')
  local tui = require('opencode.tui')
  local original

  before_each(function()
    original = config.values
  end)

  after_each(function()
    config.values = original
  end)

  local function keymap_with(user)
    config.values = vim.tbl_deep_extend('force', vim.deepcopy(config.defaults), tui.opts, user)
    keys.remove_disabled(config.values.keymap, tui.opts.keymap)
    return config.values.keymap
  end

  it('enables everything by default', function()
    local keymap = keymap_with({})
    for name in pairs(features.defaults) do
      assert.is_true(features.enabled(name), name)
    end
    for _, lhs in ipairs({ '<C-x><CR>', '<C-x>q', '<C-x>b', '<C-p>', '<C-b>', '<F2>' }) do
      assert.is_table(keymap.input_window[lhs], lhs)
    end
    assert.is_nil(keymap.output_window['<C-b>'], '<C-b> pages up in the output')
  end)

  it('removes the keys of a disabled feature and keeps the others', function()
    local keymap = keymap_with({ tui = { sidebar = false, recent_models = false } })
    assert.is_false(keymap.input_window['<C-x>b'])
    assert.is_false(keymap.output_window['<C-x>s'])
    assert.is_false(keymap.input_window['<F2>'])
    assert.is_table(keymap.input_window['<C-x>m'])
    assert.same({}, keys.keys_for('no.such.id'))
  end)

  it('keeps a key the user mapped to something else', function()
    local mine = function() end
    local keymap = keymap_with({
      tui = { palette = false },
      keymap = { input_window = { ['<C-p>'] = { mine } } },
    })
    assert.equals(mine, keymap.input_window['<C-p>'][1])
    assert.is_false(keymap.output_window['<C-p>'])
  end)

  it('uses ctrl+x q for the panel again without the queue', function()
    local api = require('opencode.api')
    local close, queued = stub(api, 'close'), stub(api, 'queued_prompts')
    keymap_with({ tui = { queue = false } }).input_window['<C-x>q'][1]()
    assert.stub(close).was_called(1)
    keymap_with({}).input_window['<C-x>q'][1]()
    assert.stub(queued).was_called(1)
    close:revert()
    queued:revert()
  end)

  it('warns about unknown feature names', function()
    config.values = vim.tbl_deep_extend('force', vim.deepcopy(config.defaults), { tui = { sidebr = false } })
    local notify = stub(vim, 'notify')
    features.validate()
    assert.stub(notify).was_called(1)
    assert.matches('sidebr', notify.calls[1].refs[1])
    notify:revert()
  end)
end)
