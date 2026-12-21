-- Feature switches of the opencode.tui recipe:
--
--   require("opencode").setup({
--     recipes = { "opencode.tui" },
--     tui = { sidebar = false, queue = false },
--   })
--
-- Everything is on by default. Switching a feature off also removes its keys,
-- <C-p> palette entries and slash commands. The plugin's own :Opencode commands
-- and Lua API keep working.

local M = {}

---@class OpencodeTuiFeatures
---@field leader_keys? boolean <C-x> keys in the panel
---@field palette? boolean <C-p> command palette
---@field sidebar? boolean Context / MCP / LSP / modified files on the right
---@field summary? boolean "+ 1 edit, 2 thoughts" lines for hidden steps
---@field model_names? boolean "provider · Model Name" in headers and footer
---@field session_picker? boolean Session picker without preview, confirm before delete
---@field image_drop? boolean Images dragged onto the panel become attachments
---@field output_fixes? boolean Drift self-heal, markdown highlighting and other workarounds
---@field new_in_tab? boolean /new opens a new session tab
---@field queue? boolean Queue prompts and manage the queue
---@field shell? boolean !command runs in the session instead of locally
---@field background? boolean Move running tools to the background
---@field recent_models? boolean Cycle recently used models
---@field reload? boolean Reload the server configuration
---@field copy_session? boolean Copy the session transcript / ID

---@type OpencodeTuiFeatures
M.defaults = {
  leader_keys = true,
  palette = true,
  sidebar = true,
  summary = true,
  model_names = true,
  session_picker = true,
  image_drop = true,
  output_fixes = true,
  new_in_tab = true,
  queue = true,
  shell = true,
  background = true,
  recent_models = true,
  reload = true,
  copy_session = true,
}

---@param name string
---@return boolean
function M.enabled(name)
  local tui = require('opencode.config').values.tui
  return not tui or tui[name] ~= false
end

---@param name? string
---@return boolean
function M.allows(name)
  return name == nil or M.enabled(name)
end

---Report misspelled names, which would otherwise be ignored silently.
function M.validate()
  for name in pairs(require('opencode.config').values.tui or {}) do
    if M.defaults[name] == nil then
      vim.notify('opencode.tui: unknown feature "' .. name .. '" in the tui option', vim.log.levels.WARN)
    end
  end
end

return M
