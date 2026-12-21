-- Floating markdown window for a /btw side answer. The answer is not part of
-- the session, so it gets its own throwaway buffer instead of the output pane.

local M = {}

---@param question string
---@param answer string
---@return integer win
function M.show(question, answer)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(answer, '\n', { plain = true }))
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = 'markdown'

  local width = math.max(40, math.min(100, math.floor(vim.o.columns * 0.7)))
  local max_height = math.max(8, math.floor(vim.o.lines * 0.6))
  local wrapped = 0
  for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    wrapped = wrapped + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / (width - 2)))
  end
  local height = math.min(max_height, wrapped)

  local title = ' /btw ' .. (question:gsub('%s+', ' '))
  if vim.fn.strdisplaywidth(title) > width - 4 then
    title = vim.fn.strcharpart(title, 0, width - 5) .. '…'
  end

  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    style = 'minimal',
    border = 'rounded',
    title = title .. ' ',
    title_pos = 'left',
    footer = ' c copy · q close ',
    footer_pos = 'right',
  })
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].conceallevel = 2

  local function close()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  vim.keymap.set('n', 'q', close, { buf = buf, nowait = true, desc = 'Close /btw answer' })
  vim.keymap.set('n', '<Esc>', close, { buf = buf, nowait = true, desc = 'Close /btw answer' })
  vim.keymap.set('n', 'c', function()
    vim.fn.setreg('+', answer)
    vim.notify('Copied /btw answer to clipboard')
  end, { buf = buf, nowait = true, desc = 'Copy /btw answer' })
  vim.api.nvim_create_autocmd('WinLeave', { buffer = buf, once = true, callback = close })

  return win
end

return M
