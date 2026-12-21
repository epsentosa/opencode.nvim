# opencode.tui

[Documentation](README.md) / opencode.tui

`opencode.tui` is a [recipe](recipes/README.md) that makes the panel look and
work like the opencode TUI. It only exists in this fork
([epsentosa/opencode.nvim](https://github.com/epsentosa/opencode.nvim)); the
rest of the plugin is [sudo-tee/opencode.nvim](https://github.com/sudo-tee/opencode.nvim)
unchanged, so upstream updates merge cleanly.

```lua
require('opencode').setup({
  recipes = { 'opencode.tui' },
  -- Recommended with it: the TUI's compact output
  ui = {
    output = {
      compact_assistant_headers = 'hidden',
      tools = { show_output = false, show_reasoning_output = false },
    },
  },
})
```

Everything the recipe maps can be changed or turned off (`false`) in your own
`keymap` table; your options always win. Hooks you set (`on_footer_render`,
`on_file_edited`, `on_done_thinking`) keep working: the recipe runs after them.

## Turn features on or off

Every feature is on by default. Switch one off with the `tui` option:

```lua
require('opencode').setup({
  recipes = { 'opencode.tui' },
  tui = {
    sidebar = false,
    queue = false,
  },
})
```

A feature that is off also loses its keys, palette entries and slash commands.
Keys you mapped yourself stay, and so do the plugin's `:Opencode` commands. A
misspelled name gives a warning. Restart Neovim after changing these.

| Name | Feature |
| --- | --- |
| `leader_keys` | All `<C-x>` keys |
| `palette` | `<C-p>` command palette |
| `sidebar` | Sidebar, `<C-x>b`, `<C-x>s`, `/status` |
| `summary` | `+ 1 edit, 2 thoughts` lines for hidden steps |
| `model_names` | Model names instead of ids in headers and footer |
| `session_picker` | Session picker without preview, confirm before delete |
| `image_drop` | Attach images dragged onto the panel |
| `output_fixes` | [Output fixes](#output-fixes) and Markdown highlighting |
| `new_in_tab` | `/new` opens a new session tab |
| `queue` | Queued prompts: `<C-x><CR>`, `<C-x>q` (closes the panel when off) |
| `shell` | `!command` runs in the session; when off it runs locally in Neovim |
| `background` | `<C-b>` moves running tools to the background |
| `recent_models` | `<F2>` / `<S-F2>` cycle recently used models |
| `reload` | `/reload` and "Reload configuration" |
| `copy_session` | "Copy session transcript" and "Copy session ID" in the palette |

## Keys (inside the panel)

`<C-x>` is the leader, like the TUI's `ctrl+x`. It is mapped in the panel's
input (normal + insert) and output windows only.

| Key | Action |
| --- | --- |
| `<C-x>l` | Switch session |
| `<C-x>n` | New session (in a new tab) |
| `<C-x>m` | Switch model |
| `<C-x>a` | Switch agent |
| `<C-x>b` / `<C-x>s` | Toggle sidebar / view status |
| `<C-x>g` | Session timeline |
| `<C-x>c` | Compact session |
| `<C-x>u` / `<C-x>r` | Undo / redo message |
| `<C-x>y` | Copy message (under the cursor, else the last one) |
| `<C-x>w` | Close tab |
| `<C-x><CR>` | Queue the prompt: send it after the agent finishes its current work |
| `<C-x>q` | Queued prompts |
| `<C-x>f` | Find in session (`/` search in the output) |
| `<C-x>R` | Redraw output |
| `<C-x><Left>` / `<C-x><Right>` | Focus the other pane |
| `<C-x>1` … `<C-x>0` | Session tab 1 … 10 |
| `<C-p>` | Command palette |
| `<S-Tab>` | Cycle agent (build / plan) |
| `<C-t>` | Cycle model variant (thinking effort) |
| `<F2>` / `<S-F2>` | Next / previous recently used model |
| `<C-b>` (input) | Move running tools to the background |
| `<C-]>` / `<C-[>` | Next / previous session tab |
| `<Esc>` | Close the panel (normal mode) |
| `<CR>` (input) | Send; picks the item when a completion menu is open |
| `<S-CR>` / `<M-CR>` (input) | New line |
| `<CR>` / `za` (output) | On a `+ 1 edit, …` line: expand / collapse its steps |

`<C-[>` needs a terminal that tells it apart from `<Esc>` (kitty keyboard
protocol / CSI u).

## Features

- **Command palette** (`<C-p>`): the TUI's "Search commands" dialog. Commands
  grouped by section with their keys, fuzzy search, skills and user commands
  from the server. Commands that take arguments put `/name ` in the input.
- **Sidebar** (right of the chat): context tokens, % of the model's context and
  cost; MCP servers with status (`<CR>` connects / disconnects); LSP clients;
  modified files of the session with `+adds -dels` (`<CR>` opens the diff). It
  opens and closes with the panel; `<C-x>b` hides it for the rest of the
  Neovim session.
- **Step summaries**: with tool / reasoning output hidden, each reply starts
  with `+ 1 edit, 2 thoughts, 1 read` instead of the plugin's per-step lines.
  The palette's "Toggle tool output" / "Toggle thinking" show every step again.
- **Model names** in headers and footer: `provider · Claude Opus 5.5` instead
  of the raw `provider/model-id`.
- **Queued prompts** (V2): `<C-x><CR>` queues the input instead of steering the
  agent with it; it shows as `QUEUED` until it runs. In the list (`<C-x>q`),
  `<CR>` sends a prompt right away, `<C-u>` puts its text back in the input and
  `<C-d>` deletes it. Attachments of a prompt you take back are not restored.
- **Shell mode** (V2): `!git status` runs in the session's directory on the
  server. The command and output stay in the conversation, and the agent sees
  them with your next prompt.
- **Reload** (`/reload`, V2): reloads config, agents, skills, MCP servers and
  plugins for every project the server has open, and cancels permission
  requests and questions that are waiting there.
- **Session picker**: no preview pane; `<C-d>` asks before deleting and closes
  a deleted session's tab.
- **`/new`** opens a new session tab instead of replacing the current one.
- **Image drop**: dragging image files from the file manager onto the panel
  attaches them (`@pasted_image_…`) instead of pasting their paths.
- **Markdown**: treesitter markdown highlighting in opencode buffers, which
  [render-markdown.nvim](https://github.com/MeanderingProgrammer/render-markdown.nvim)
  needs for `**bold**` and `` `code` ``.

## Output fixes

- **Drift self-heal.** While a session streams, the renderer updates the output
  part by part and records which lines each message and part own. If those
  records stop matching the buffer, later updates land on the wrong lines:
  repeated empty agent headers, a code-block background running to the end of
  the output, text in the wrong place. Before this fix only a full re-render
  (for example scrolling to the top, which loads more history) repaired it.
  Now, 300 ms after each streamed update, the buffer is compared with the
  renderer's cached output for every part and message; on a mismatch the
  output is re-rendered from cache (at most every 2 s), keeping the view at the
  bottom when it was following the stream, else on the same message.
  `<C-x>R` / palette "Redraw output" does the same by hand.
  `:lua =require('opencode.tui.fixes').stats` shows checks, drifts and the
  last mismatch.
- **Hints past the end of the buffer** (`contextual_actions.lua: Invalid
  'line': out of range`) are skipped and trigger the same re-render.
- **"multiple inputs delivered in one execution"** (a prompt sent while the
  agent works is merged into the running turn, and still delivered) goes to
  the log file instead of a notification.

## Tests

`tests/tui/drift_spec.lua` replays every fixture with these settings, with and
without the summary wrapper and with a 2-message render window, and checks
that the streamed buffer equals a full render and that the drift check has no
false positives:

```sh
LUA_PATH='./?.lua;./?/init.lua;;' ./run_tests.sh -t tests/tui/drift_spec.lua
```

(`LUA_PATH` is needed on Neovim 0.13, whose default `package.path` no longer
has `./?.lua`.)

## Keeping up with upstream

```sh
git fetch upstream
git merge upstream/main
```

`opencode.tui` only adds files (`lua/opencode/tui/`, `tests/tui/`, this page)
and patches plugin functions at runtime, so merges don't conflict. After a
merge, run the drift spec: a renamed upstream function shows up there first.
