local assert = require('luassert')

describe('opencode.ui.completion', function()
  local completion
  local mock_config

  before_each(function()
    mock_config = {
      get_key_for_function = function(category, key)
        local keys = {
          input_window = {
            mention = '@',
            slash_commands = '/',
            context_items = '#',
          },
        }
        return keys[category] and keys[category][key]
      end,
      ui = {
        completion = {
          file_sources = {
            enabled = true,
            max_files = 10,
            ignore_patterns = {},
          },
        },
      },
    }

    package.loaded['opencode.config'] = mock_config
    package.loaded['opencode.ui.completion'] = nil
    package.loaded['opencode.ui.completion.files'] = nil
    package.loaded['opencode.ui.completion.subagents'] = nil
    package.loaded['opencode.ui.completion.commands'] = nil
    package.loaded['opencode.ui.completion.context'] = nil
    package.loaded['opencode.ui.completion.skills'] = nil

    completion = require('opencode.ui.completion')
    completion._sources = {}
    completion._pending = {}
    completion._last_line = ''
    completion._last_col = 0
  end)

  after_each(function()
    package.loaded['opencode.config'] = nil
    package.loaded['opencode.ui.completion'] = nil
    package.loaded['opencode.ui.completion.files'] = nil
    package.loaded['opencode.ui.completion.subagents'] = nil
    package.loaded['opencode.ui.completion.commands'] = nil
    package.loaded['opencode.ui.completion.context'] = nil
    package.loaded['opencode.ui.completion.skills'] = nil
  end)

  describe('setup', function()
    it('registers all built-in sources', function()
      local registered = {}

      package.loaded['opencode.ui.completion.files'] = {
        get_source = function()
          return { name = 'files', priority = 10, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.subagents'] = {
        get_source = function()
          return { name = 'subagents', priority = 5, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.commands'] = {
        get_source = function()
          return { name = 'commands', priority = 8, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.context'] = {
        get_source = function()
          return { name = 'context', priority = 1, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.skills'] = {
        get_source = function()
          return { name = 'skills', priority = 1, complete = function() end }
        end,
        get_mention_source = function()
          return { name = 'skill_mentions', priority = 1, complete = function() end }
        end,
      }

      package.loaded['opencode.ui.completion'] = nil
      completion = require('opencode.ui.completion')
      completion._sources = {}

      completion.setup()

      local sources = completion.get_sources()
      assert.are.equal(6, #sources)

      for _, s in ipairs(sources) do
        registered[s.name] = true
      end
      assert.is_true(registered['files'])
      assert.is_true(registered['subagents'])
      assert.is_true(registered['commands'])
      assert.is_true(registered['context'])
      assert.is_true(registered['skills'])
      assert.is_true(registered['skill_mentions'])
    end)

    it('sorts sources in descending priority order after setup', function()
      package.loaded['opencode.ui.completion.files'] = {
        get_source = function()
          return { name = 'files', priority = 10, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.subagents'] = {
        get_source = function()
          return { name = 'subagents', priority = 5, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.commands'] = {
        get_source = function()
          return { name = 'commands', priority = 8, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.context'] = {
        get_source = function()
          return { name = 'context', priority = 1, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.skills'] = {
        get_source = function()
          return { name = 'skills', priority = 1, complete = function() end }
        end,
        get_mention_source = function()
          return { name = 'skill_mentions', priority = 1, complete = function() end }
        end,
      }

      package.loaded['opencode.ui.completion'] = nil
      completion = require('opencode.ui.completion')
      completion._sources = {}

      completion.setup()

      local sources = completion.get_sources()
      for i = 1, #sources - 1 do
        assert.is_true((sources[i].priority or 0) >= (sources[i + 1].priority or 0))
      end
    end)

    it('sources without priority are treated as priority 0', function()
      package.loaded['opencode.ui.completion.files'] = {
        get_source = function()
          return { name = 'files', complete = function() end } -- no priority
        end,
      }
      package.loaded['opencode.ui.completion.subagents'] = {
        get_source = function()
          return { name = 'subagents', priority = 5, complete = function() end }
        end,
      }
      package.loaded['opencode.ui.completion.commands'] = {
        get_source = function()
          return { name = 'commands', complete = function() end } -- no priority
        end,
      }
      package.loaded['opencode.ui.completion.context'] = {
        get_source = function()
          return { name = 'context', complete = function() end } -- no priority
        end,
      }
      package.loaded['opencode.ui.completion.skills'] = {
        get_source = function()
          return { name = 'skills', priority = 1, complete = function() end }
        end,
        get_mention_source = function()
          return { name = 'skill_mentions', priority = 1, complete = function() end }
        end,
      }

      package.loaded['opencode.ui.completion'] = nil
      completion = require('opencode.ui.completion')
      completion._sources = {}

      assert.has_no.errors(function()
        completion.setup()
      end)

      local sources = completion.get_sources()
      assert.are.equal(6, #sources)
    end)
  end)

  describe('open_after_trigger', function()
    local buf, calls, visible

    before_each(function()
      calls, visible = 0, false
      package.loaded['cmp'] = {
        visible = function()
          return visible
        end,
        complete = function()
          calls = calls + 1
        end,
      }
      buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_set_current_buf(buf)
      -- Lets the cursor sit after the last char, as in insert mode
      vim.wo.virtualedit = 'onemore'
    end)

    after_each(function()
      package.loaded['cmp'] = nil
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    local function type_line(line)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { line })
      vim.api.nvim_win_set_cursor(0, { 1, #line })
      vim.api.nvim_exec_autocmds('TextChangedI', { buffer = buf })
    end

    it('opens nvim-cmp when the trigger starts the line', function()
      completion.open_after_trigger(buf, '@')
      type_line('@')
      assert.are.equal(1, calls)
    end)

    it('leaves an already visible menu alone', function()
      visible = true
      completion.open_after_trigger(buf, '/')
      type_line('/')
      assert.are.equal(0, calls)
    end)

    it('fires once and ignores text without the trigger', function()
      completion.open_after_trigger(buf, '@')
      type_line('x')
      type_line('@')
      assert.are.equal(0, calls)
    end)
  end)
end)
