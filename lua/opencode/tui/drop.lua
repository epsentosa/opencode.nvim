-- Drag an image from Finder onto the opencode panel (input or output window) ->
-- attached in the input window like the opencode TUI does, instead of pasting
-- its path as text.
--
-- The terminal delivers a drop as a paste of the file path(s), e.g.
--   /Users/me/Pictures/Screenshot\ 2026-12-21\ at\ 03.28.24.png
-- Sent as-is, a leading "/" makes the plugin read it as a slash command
-- ("Unknown command: Users/...") and the prompt is lost. Here, when the whole
-- paste is one or more existing image files, each one is copied into a temp dir
-- as pasted_image_<name>.<ext> and inserted as an @mention + context file, the
-- same way the plugin's own "Paste image" (clipboard) does. The copy is needed
-- because the plugin only attaches files inside cwd or its pasted_image_ temp
-- files. Any other paste is left untouched.

local M = {}

local IMAGE_EXT = { png = true, jpg = true, jpeg = true, gif = true, webp = true }

local temp_dir

local function get_temp_dir()
  if not temp_dir then
    temp_dir = vim.fn.tempname()
    vim.fn.mkdir(temp_dir, 'p')
  end
  return temp_dir
end

-- Split pasted text into paths: shell-escaped ("\ "), quoted ('...'/"...") or
-- file:// URLs, separated by whitespace/newlines.
local function split_paths(text)
  local paths, cur, quote, i = {}, nil, nil, 1
  local function push()
    if cur then
      table.insert(paths, cur)
      cur = nil
    end
  end
  while i <= #text do
    local c = text:sub(i, i)
    if quote then
      if c == quote then
        quote = nil
      else
        cur = (cur or '') .. c
      end
    elseif c == '\\' and i < #text then
      i = i + 1
      cur = (cur or '') .. text:sub(i, i)
    elseif c == "'" or c == '"' then
      quote = c
      cur = cur or ''
    elseif c:match('%s') then
      push()
    else
      cur = (cur or '') .. c
    end
    i = i + 1
  end
  push()
  for n, p in ipairs(paths) do
    if p:find('^file://') then
      paths[n] = vim.uri_to_fname(p)
    end
  end
  return paths
end

-- Image file paths if the paste is nothing but existing image files, else nil
local function image_paths(text)
  if #text > 4096 then
    return nil
  end
  local paths = split_paths(text)
  if #paths == 0 then
    return nil
  end
  for n, p in ipairs(paths) do
    -- Extension first, so ordinary text (JSON, code) bails out right away.
    -- vim.fs.normalize only expands ~ and $ENV; vim.fn.expand would also
    -- interpret {}, %, #, <cfile>, ... and throw (E220) on JSON.
    local ext = vim.fn.fnamemodify(p, ':e'):lower()
    if not IMAGE_EXT[ext] then
      return nil
    end
    p = vim.fs.normalize(p)
    if vim.fn.filereadable(p) ~= 1 then
      return nil
    end
    paths[n] = p
  end
  return paths
end

-- Copy into the temp dir under a mention-safe name; returns the mention name
local function stage(path)
  local base = vim.fn.fnamemodify(path, ':t:r'):gsub('[^%w_%-%.]+', '_')
  local ext = vim.fn.fnamemodify(path, ':e'):lower()
  local name = 'pasted_image_' .. base .. '.' .. ext
  local dest = get_temp_dir() .. '/' .. name
  local ok, err = vim.uv.fs_copyfile(path, dest)
  if not ok then
    vim.notify('Could not attach image: ' .. tostring(err), vim.log.levels.ERROR)
    return nil
  end
  require('opencode.context').add_file(dest)
  return name
end

-- The opencode windows (state.windows) if `buf` is its input or output buffer
local function opencode_windows(buf)
  local windows = require('opencode.state').windows
  if windows and (windows.input_buf == buf or windows.output_buf == buf) then
    return windows
  end
end

function M.setup()
  -- Mentions are re-resolved when the prompt is restored (history, etc.); let
  -- the plugin find our copies too.
  local image_handler = require('opencode.image_handler')
  local restore = image_handler.restore_img_path
  image_handler.restore_img_path = function(name)
    local path = restore(name)
    if path then
      return path
    end
    if temp_dir and name:find('^pasted_image_') then
      path = temp_dir .. '/' .. name
      return vim.fn.getfsize(path) > 0 and path or nil
    end
  end

  local paste = vim.paste
  vim.paste = function(lines, phase)
    -- Only single-chunk pastes (a drop is never streamed in parts)
    local windows = phase == -1 and opencode_windows(vim.api.nvim_get_current_buf())
    if windows then
      -- Never let the drop detection break a normal paste
      local ok, paths = pcall(image_paths, table.concat(lines, '\n'))
      if ok and paths then
        -- Dropped on the (read-only) output window: attach in the input window
        if vim.api.nvim_get_current_buf() ~= windows.input_buf then
          if not (windows.input_win and vim.api.nvim_win_is_valid(windows.input_win)) then
            return true
          end
          vim.api.nvim_set_current_win(windows.input_win)
        end
        local mentions = {}
        for _, p in ipairs(paths) do
          local name = stage(p)
          if name then
            table.insert(mentions, '@' .. name)
          end
        end
        if #mentions == 0 then
          return true
        end
        local ret = paste({ table.concat(mentions, ' ') .. ' ' }, phase)
        require('opencode.ui.mention').highlight_all_mentions(vim.api.nvim_get_current_buf())
        return ret
      end
    end
    return paste(lines, phase)
  end
end

return M
