local icons = require('opencode.ui.icons')
local Promise = require('opencode.promise')

local M = {}

local custom_kind = require('opencode.ui.completion.kind')

---Skills of the current server and directory; empty when not connected.
---@return OpencodeSkill[]
local function list_skills()
  local state = require('opencode.state')
  local connection = state and state.opencode_server
  if not connection or not connection.operations then
    return {}
  end

  local ok, skills = pcall(function()
    local util = require('opencode.util')
    return connection.operations
      .list_skills(
        connection,
        { directory = state.current_cwd or vim.fn.getcwd() },
        util.apply_path_map,
        util.apply_reverse_path_map
      )
      :await()
  end)
  if not ok or not skills then
    return {}
  end
  ---@cast skills OpencodeSkill[]
  return skills
end

---@type CompletionSource
local skill_source = {
  name = 'skills',
  priority = 1,
  custom_kind = custom_kind.register('skills', icons.get('skill')),
  complete = Promise.async(function(context)
    local config = require('opencode.config')
    local expected_trigger = config.get_key_for_function('input_window', 'slash_commands') or '/'
    if context.trigger_char ~= expected_trigger then
      return {}
    end

    if not context.line:match('^' .. vim.pesc(expected_trigger) .. '[^%s/]*$') then
      return {}
    end

    local items = {}

    for _, skill in ipairs(list_skills()) do
      local item = {
        label = expected_trigger .. skill.name .. ' *',
        kind = 'skill',
        kind_icon = icons.get('skill'),
        detail = skill.description or '',
        insert_text = skill.name .. ' ',
        source_name = 'skills',
        data = {
          name = skill.name,
          content = skill.content,
        },
      }
      table.insert(items, item)
    end

    local sort_util = require('opencode.ui.completion.sort')
    sort_util.sort_by_relevance(items, context.input)

    return items
  end),
  get_trigger_character = function()
    local config = require('opencode.config')
    return config.get_key_for_function('input_window', 'slash_commands') or '/'
  end,
}

-- @skill anywhere in the prompt, like the opencode TUI: attached to the message
-- as a skill (not as the skill's folder). Priority 1 lists skills before files.
---@type CompletionSource
local skill_mention_source = {
  name = 'skill_mentions',
  priority = 1,
  custom_kind = custom_kind.register('skill_mentions', icons.get('skill')),
  complete = Promise.async(function(context)
    local config = require('opencode.config')
    local expected_trigger = config.get_key_for_function('input_window', 'mention') or '@'
    if context.trigger_char ~= expected_trigger then
      return {}
    end

    local items = {}
    local input_lower = context.input:lower()
    for _, skill in ipairs(list_skills()) do
      if input_lower == '' or skill.name:lower():find(input_lower, 1, true) then
        table.insert(items, {
          label = skill.name .. ' (skill)',
          kind = 'skill',
          kind_icon = icons.get('skill'),
          detail = 'Skill',
          documentation = skill.description,
          insert_text = skill.name,
          source_name = 'skill_mentions',
          data = { name = skill.name },
        })
      end
    end

    local sort_util = require('opencode.ui.completion.sort')
    sort_util.sort_by_relevance(items, context.input)

    return items
  end),
  on_complete = function(item)
    require('opencode.context').add_skill(item.data.name)
    local windows = require('opencode.state').windows
    if windows and windows.input_buf then
      require('opencode.ui.mention').highlight_all_mentions(windows.input_buf)
    end
  end,
  get_trigger_character = function()
    local config = require('opencode.config')
    return config.get_key_for_function('input_window', 'mention')
  end,
}

---Get the skill completion source
---@return CompletionSource
function M.get_source()
  return skill_source
end

---Get the @skill mention completion source
---@return CompletionSource
function M.get_mention_source()
  return skill_mention_source
end

return M
