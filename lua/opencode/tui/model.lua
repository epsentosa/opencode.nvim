-- Show the model's display name (with version) in opencode.nvim, like the TUI.
--
-- The plugin prints the raw "provider/model" id, e.g. "claude-agent/opus".
-- The provider catalog it already loads has the display name ("Claude Opus 5.5"),
-- so the message header and the footer show "claude-agent · Claude Opus 5.5".
-- Falls back to the raw id until the catalog is loaded or if a model is unknown.

local M = {}

---@param id string|nil "provider/model"
---@return string|nil
local function label_for_id(id)
  if type(id) ~= 'string' then
    return nil
  end
  local provider, model = id:match('^([^/]+)/(.+)$')
  if not provider then
    return nil
  end
  local ok, info = pcall(require('opencode.config_file').get_model_info, provider, model)
  if ok and info and type(info.name) == 'string' and info.name ~= '' then
    return provider .. ' · ' .. info.name
  end
end

--- hooks.on_footer_render: replace the raw model id segment.
function M.footer_hook(segments)
  local id = require('opencode.state').current_model
  local label = label_for_id(id)
  if label then
    for _, seg in ipairs(segments) do
      if seg[1] == id then
        seg[1] = label
      end
    end
  end
  return segments
end

function M.setup()
  local formatter = require('opencode.ui.formatter')
  if formatter._tui_model then
    return
  end
  formatter._tui_model = true

  local format_header = formatter.format_message_header
  formatter.format_message_header = function(message, previous_message)
    local output = format_header(message, previous_message)
    local model = type(message) == 'table' and message.model
    local id = model and model.providerID and model.modelID and (model.providerID .. '/' .. model.modelID)
    local label = label_for_id(id)
    if id and not label then
      M.request_catalog()
    end
    if label then
      for _, marks in pairs(output.extmarks or {}) do
        for _, mark in ipairs(marks) do
          if type(mark) == 'table' and mark.virt_text then
            for _, chunk in ipairs(mark.virt_text) do
              if chunk[1] == id then
                chunk[1] = label
              end
            end
          end
        end
      end
    end
    return output
  end
end

-- Fetch the provider catalog once (lazily, when a header is first drawn
-- without it) and re-render so headers/footer pick up the display names.
local requested = false
function M.request_catalog()
  if requested then
    return
  end
  requested = true
  vim.schedule(function()
    pcall(function()
      require('opencode.config_file').get_opencode_providers():and_then(function(resp)
        if not resp then
          requested = false -- failed; try again on the next render
          return
        end
        vim.schedule(function()
          pcall(require('opencode.ui.ui').render_output_from_cache)
          pcall(require('opencode.ui.footer').render)
        end)
      end)
    end)
  end)
end

return M
