local M = {}
local config = require('opencode.config')
local base_picker = require('opencode.ui.base_picker')

---A prompt the agent has not received yet, as the server lists it.
---@class OpencodeQueuedPrompt
---@field id string
---@field delivery 'steer'|'queue'
---@field payload {text: string}
---@field time {created: number}

---@class OpencodeQueuePickerHandlers
---@field send_now fun(prompt: OpencodeQueuedPrompt)
---@field undo fun(prompt: OpencodeQueuedPrompt)
---@field delete fun(prompt: OpencodeQueuedPrompt): Promise<boolean>

---@param prompt OpencodeQueuedPrompt
---@param width? number
---@return PickerItem
local function format_prompt(prompt, width)
  local text = vim.trim(prompt.payload.text):gsub('\n', '↵')
  return base_picker.create_time_picker_item(text, prompt.time.created, nil, width)
end

---@param prompts OpencodeQueuedPrompt[]
---@param handlers OpencodeQueuePickerHandlers
---@return boolean
function M.pick(prompts, handlers)
  local keymap = config.keymap.queue_picker
  return base_picker.pick({
    items = prompts,
    format_fn = format_prompt,
    actions = {
      undo = {
        key = keymap.undo,
        label = 'back to input',
        fn = function(selected)
          handlers.undo(selected)
        end,
        reload = false,
      },
      delete = {
        key = keymap.delete,
        label = 'delete',
        fn = function(selected, opts)
          return handlers.delete(selected):and_then(function(deleted)
            if not deleted then
              return opts.items
            end
            return vim.tbl_filter(function(prompt)
              return prompt.id ~= selected.id
            end, opts.items)
          end)
        end,
        reload = true,
      },
    },
    callback = function(selected)
      if selected then
        handlers.send_now(selected)
      end
    end,
    title = 'Queued prompts (enter: send now)',
    width = config.ui.picker_width,
    layout_opts = config.ui.picker,
  })
end

return M
