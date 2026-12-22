-- Session picker tweaks for opencode.nvim (<C-x>l in the panel):
--   * no preview pane (the list gets the full width, nothing loads while scrolling)
--   * deleting (<C-d>) asks for confirmation first; default answer is No
--
-- Implemented by wrapping base_picker.pick (session_picker calls it through the
-- module table) and only touching the session picker, so other opencode
-- pickers keep their previews. The plugin itself is untouched.

local M = {}

local function is_session_picker(opts)
  return type(opts) == 'table'
    and type(opts.title) == 'string'
    and opts.title:find('^Select A Session') ~= nil
    and type(opts.actions) == 'table'
    and type(opts.actions.delete) == 'table'
end

---@param selected table|table[] one session or a list of sessions
local function confirm_delete(selected)
  local list = (type(selected) == 'table' and selected.id == nil) and selected or { selected }
  local msg
  if #list == 1 then
    local title = list[1].title or list[1].id or '?'
    msg = string.format('Delete session "%s"?', title)
  else
    msg = string.format('Delete %d sessions?', #list)
  end
  return vim.fn.confirm(msg, '&Yes\n&No', 2) == 1
end

function M.setup()
  local base_picker = require('opencode.ui.base_picker')
  if base_picker._tui_session_tweaks then
    return
  end
  base_picker._tui_session_tweaks = true

  local pick = base_picker.pick
  base_picker.pick = function(opts)
    if is_session_picker(opts) then
      opts.preview = false
      opts.preview_fn = nil

      local delete = opts.actions.delete
      if not delete._tui_confirm then
        local delete_fn = delete.fn
        delete.fn = function(selected, picker_opts)
          if not confirm_delete(selected) then
            -- Cancelled: keep the list as it is
            return picker_opts and picker_opts.items or nil
          end
          return delete_fn(selected, picker_opts)
        end
        delete._tui_confirm = true
      end
    end
    return pick(opts)
  end
end

return M
