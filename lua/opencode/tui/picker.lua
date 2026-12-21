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

local function session_ids(selected)
  local list = (type(selected) == 'table' and selected.id == nil) and selected or { selected }
  local ids = {}
  for _, s in ipairs(list) do
    if type(s) == 'table' and s.id then
      table.insert(ids, s.id)
    end
  end
  return ids
end

--- The plugin's delete swaps the current tab away from a deleted session but
--- never closes background tabs still holding one, which leaves stale tabs.
--- Close those; they are never the active tab, so the panel stays as it is.
function M.close_stale_tabs(ids)
  local tabs = require('opencode.state.session_tabs')
  local runtime = require('opencode.services.session_runtime')
  for _, id in ipairs(ids) do
    local ok, owner = pcall(tabs.owner_of, id)
    if ok and owner and owner.active_session and owner.active_session.id == id then
      pcall(runtime.close_session_tab, owner.id)
    end
  end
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
          local ids = session_ids(selected)
          return require('opencode.promise').wrap(delete_fn(selected, picker_opts)):and_then(function(items)
            M.close_stale_tabs(ids)
            return items
          end)
        end
        delete._tui_confirm = true
      end
    end
    return pick(opts)
  end
end

return M
