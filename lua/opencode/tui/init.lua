-- opencode.tui: makes the opencode.nvim panel look and work like the opencode TUI.
--
-- A recipe (see docs/recipes/README.md), so the rest of the plugin stays as
-- upstream ships it:
--
--   require("opencode").setup({ recipes = { "opencode.tui" }, ... })
--
-- Options in `M.opts` merge beneath the user's, so any key can still be
-- changed or turned off (`false`) in setup(). Hooks are chained with the
-- user's, not replaced. See docs/tui.md.
--
--   keys     <C-x> leader keys like the TUI (opencode.tui.keys)
--   palette  <C-p> command palette (opencode.tui.palette)
--   sidebar  context / MCP / LSP / modified files (opencode.tui.sidebar)
--   summary  "+ 1 edit, 2 thoughts" lines for hidden steps (opencode.tui.summary)
--   model    "provider · Model Name" in headers and footer (opencode.tui.model)
--   picker   session picker without preview, confirm before delete
--   features on/off switches for all of these: tui = { sidebar = false }
--   drop     images dragged in from the file manager become attachments
--   fixes    output drift self-heal and other workarounds (opencode.tui.fixes)

local M = {}

local keys = require('opencode.tui.keys')
local features = require('opencode.tui.features')

local function palette()
  require('opencode.tui.palette').open()
end

local function summary_or(fallback)
  return function()
    if not require('opencode.tui.summary').toggle_at_cursor() then
      fallback()
    end
  end
end

-- Shift/Alt+Enter: line break. Fed with "n" (no remap) so it never triggers the
-- submit mapping, and "i" (front of the queue) so it lands before keys typed
-- right after it.
local function newline()
  local key = vim.api.nvim_get_mode().mode:sub(1, 1) == 'i' and '<CR>' or 'o'
  vim.api.nvim_feedkeys(vim.keycode(key), 'ni', false)
end

M.opts = {
  tui = features.defaults,
  keymap = {
    output_window = vim.tbl_extend('force', keys.panel_keymaps({ 'n' }), {
      -- On a "+ 1 edit, 2 thoughts" summary line: expand/collapse its steps
      ['<CR>'] = {
        summary_or(function()
          require('opencode.api').jump_to_target_at_cursor()
        end),
        desc = 'Toggle step summary / jump to target at cursor',
      },
      ['za'] = {
        summary_or(function()
          pcall(vim.cmd, 'normal! za')
        end),
        desc = 'Toggle step summary / fold',
      },
      ['<S-Tab>'] = { 'switch_mode', mode = { 'n' }, desc = 'Switch agent (build/plan)' },
      ['<C-p>'] = { palette, mode = { 'n' }, desc = 'Opencode keymap palette' },
      ['<C-t>'] = { 'cycle_variant', mode = { 'n' }, desc = 'Cycle model variant (thinking effort)' },
      -- <C-[> (previous tab) is mapped in setup(), see below
      ['<C-]>'] = { 'next_session_tab', mode = { 'n' }, desc = 'Next session tab' },
      ['<F2>'] = { 'next_recent_model', mode = { 'n' }, desc = 'Next recently used model' },
      ['<S-F2>'] = { 'prev_recent_model', mode = { 'n' }, desc = 'Previous recently used model' },
    }),
    -- <C-x> keys in insert mode too (like typing ctrl+x m in the TUI prompt)
    input_window = vim.tbl_extend('force', keys.panel_keymaps({ 'n', 'i' }), {
      -- Enter sends, Shift/Alt+Enter add a line. Lowercase "<cr>"/"<S-cr>": the
      -- same table keys as the plugin's defaults, so these replace them.
      -- defer_to_completion: with a completion menu open, Enter picks the item.
      ['<cr>'] = { 'submit_input_prompt', mode = { 'n', 'i' }, desc = 'Submit prompt', defer_to_completion = true },
      ['<S-cr>'] = { newline, mode = { 'n', 'i' }, desc = 'New line' },
      -- Mapped so Neovim doesn't split Alt+Enter into <Esc><CR> (= submit)
      ['<M-cr>'] = { newline, mode = { 'n', 'i' }, desc = 'New line' },
      ['<S-Tab>'] = {
        'switch_mode',
        mode = { 'n', 'i' },
        desc = 'Switch agent (build/plan)',
        defer_to_completion = true,
      },
      ['<C-p>'] = { palette, mode = { 'n', 'i' }, desc = 'Opencode keymap palette', defer_to_completion = true },
      ['<C-t>'] = {
        'cycle_variant',
        mode = { 'n', 'i' },
        desc = 'Cycle model variant (thinking effort)',
        defer_to_completion = true,
      },
      ['<C-]>'] = { 'next_session_tab', mode = { 'n', 'i' }, desc = 'Next session tab' },
      ['<F2>'] = { 'next_recent_model', mode = { 'n', 'i' }, desc = 'Next recently used model' },
      ['<S-F2>'] = { 'prev_recent_model', mode = { 'n', 'i' }, desc = 'Previous recently used model' },
      -- Input only: in the output <C-b> stays "page up"
      ['<C-b>'] = {
        'background_tools',
        mode = { 'n', 'i' },
        desc = 'Move running tools to the background',
        defer_to_completion = true,
      },
    }),
  },
}

---Run `extra` after the user's hook (if any) of the same name.
local function chain_hook(name, extra)
  local hooks = require('opencode.config').values.hooks
  local user = hooks[name]
  hooks[name] = function(...)
    if user then
      pcall(user, ...)
    end
    return extra(...)
  end
end

local function setup_hooks()
  local hooks = require('opencode.config').values.hooks
  if features.enabled('model_names') then
    -- Footer: "provider · Model Name"; a user hook runs first and may hide it (nil)
    local user_footer = hooks.on_footer_render
    hooks.on_footer_render = function(segments)
      if user_footer then
        segments = user_footer(segments)
        if segments == nil then
          return nil
        end
      end
      return require('opencode.tui.model').footer_hook(segments)
    end
  end
  if features.enabled('sidebar') then
    chain_hook('on_file_edited', function()
      require('opencode.tui.sidebar').on_file_edited()
    end)
    chain_hook('on_done_thinking', function(session)
      require('opencode.tui.sidebar').on_done_thinking(session)
    end)
  end
  if features.enabled('output_fixes') then
    chain_hook('on_done_thinking', function()
      vim.schedule(require('opencode.tui.fixes').check)
    end)
  end
end

-- <C-[> = previous session tab, <Esc> = close (unless the user disabled the
-- <esc> close key, see keys.esc_closes), inside the panel only.
-- Not in the keymap table: the plugin treats <C-[> and <Esc> as the same key
-- (both are "\27" raw) and would silently skip one of them. Neovim keeps them
-- apart when the terminal supports it. In the input buffer also in insert mode,
-- so one press switches tabs while typing; insert-mode <Esc> is mapped to
-- itself so a plain Esc (an exact match) still leaves insert mode. Same in
-- normal mode when <Esc> doesn't close: mapped to itself, or a raw Esc would
-- fall through to <C-[> and switch tabs.
local function setup_esc_keys()
  vim.api.nvim_create_autocmd('BufEnter', {
    group = vim.api.nvim_create_augroup('opencode-tui-tabs', { clear = true }),
    callback = function(ev)
      local ft = vim.bo[ev.buf].filetype
      if ft ~= 'opencode' and ft ~= 'opencode_output' then
        return
      end
      local prev_tab = function()
        require('opencode.api').prev_session_tab()
      end
      if require('opencode.ui.dialog').holds_key(ev.buf, '<Esc>') then
        -- <Esc> dismisses the open question / permission; the dialog restores ours
      elseif require('opencode.tui.keys').esc_closes() then
        vim.keymap.set('n', '<Esc>', function()
          require('opencode.api').close()
        end, { buf = ev.buf, silent = true, desc = 'Close Opencode windows' })
      else
        vim.keymap.set('n', '<Esc>', '<Esc>', { buf = ev.buf, silent = true, desc = 'Esc (panel stays open)' })
      end
      vim.keymap.set('n', '<C-[>', prev_tab, { buf = ev.buf, silent = true, desc = 'Previous session tab' })
      if ft == 'opencode' then
        vim.keymap.set('i', '<Esc>', '<Esc>', { buf = ev.buf, silent = true, desc = 'Leave insert mode' })
        vim.keymap.set('i', '<C-[>', prev_tab, { buf = ev.buf, silent = true, desc = 'Previous session tab' })
      end
    end,
  })
end

-- /new opens a new session tab (like <C-x>n) instead of replacing the current
-- tab's session. Typed, picked and palette slash commands all read this one
-- table. "session tab [title]" = :Opencode session tab.
local function setup_new_command()
  local def = require('opencode.commands.slash').get_builtin_command_definitions()['/new']
  if def then
    def.preset_args = { 'tab' }
    def.cmd_str = 'session tab'
    def.desc = 'New session tab'
  end
end

-- /copy, /find, /status, /reload like the TUI. A name the user registered first wins.
local function setup_slash_commands()
  local registry = require('opencode.services.slash_registry')
  local registered = registry.list()
  for name, def in pairs(keys.slash) do
    if not registered[name] and features.allows(def.feature) then
      registry.register({
        name = name,
        desc = def.desc,
        fn = function()
          def.fn()
        end,
      })
    end
  end
end

-- Feature -> setup of the module that implements it
local modules = {
  { 'new_in_tab', setup_new_command },
  { 'summary', 'opencode.tui.summary' },
  { 'model_names', 'opencode.tui.model' },
  { 'session_picker', 'opencode.tui.picker' },
  { 'sidebar', 'opencode.tui.sidebar' },
  { 'image_drop', 'opencode.tui.drop' },
  { 'output_fixes', 'opencode.tui.fixes' },
}

function M.setup()
  local config = require('opencode.config').values
  features.validate()
  keys.remove_disabled(config.keymap, M.opts.keymap)
  config.shell_in_session = config.shell_in_session or features.enabled('shell')
  setup_hooks()
  setup_esc_keys()
  setup_slash_commands()
  for _, module in ipairs(modules) do
    if features.enabled(module[1]) then
      local setup = module[2]
      if type(setup) == 'string' then
        setup = require(setup).setup
      end
      setup()
    end
  end
end

return M
