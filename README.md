# straps-render.nvim

Use this plugin to decorate editable Straps transcripts in Neovim 0.12. It leaves buffer text intact. Each renderer owns a separate extmark namespace.

## Setup

Install straps.nvim with its Tree-sitter parser. Add both plugins to `runtimepath`. Remove `straps` from `render-markdown.nvim`'s `file_types`. **Call setup before opening a session.**

```lua
require('straps').setup()
require('straps-render').setup({
  renderers = { markdown = { enabled = true, tables = true, headings = true, code_blocks = true } },
})
```

Open a new session. Enter `**bold**` and move the cursor away. Use `:StrapsRenderDisable` to restore native Markdown, `:StrapsRenderEnable` to reattach and `:StrapsRenderRefresh` to repaint the current buffer.

The plugin installs a Straps injection query derived from the runtime files. It suppresses native Markdown for participating buffers. Other runtime query overrides for Straps injections conflict with this setup. Markdown skips buffers without the active Straps highlighter or with an older cached query. Restart with setup loaded before the session in either case. The query identity check uses Neovim's private `_injection_query` field.

## Add a renderer

```lua
local r = require('straps-render')
r.register('errors', {
  matches = function(block)
    return block.kind == 'tool_result' and block.attrs and block.attrs.is_error
  end,
  render = function(block, ctx)
    ctx:highlight(block.range, 'DiagnosticError')
  end,
})
```

Inspect an error result with `is_error` in its marker attributes. Run `:lua require('straps-render').set_enabled('errors', false)` to remove its highlight. Pass `true` to restore it. Setup options under `renderers.errors` reach `ctx.options`. Set `enabled = false` there to disable it across buffers.

Renderers receive nonempty regions. `kind` identifies `preamble`, `system`, `user`, `assistant`, `tool_use`, `tool_result` or `draft`. `attrs` holds marker attributes when present. `marker` gives the marker row when present. Marker prose (`inline = true`) and body text form separate regions. `lines` contains source text for the region. `range` contains zero-based start row, start byte column, end row and exclusive end byte column. Treat regions as read-only.

`ctx.buf` identifies the buffer. Use `ctx:mark(row, col, opts)` for native extmark options, `ctx:text(row, col, chunks)` for virtual text, `ctx:lines(row, lines, above)` for virtual lines and `ctx:conceal(row, col, stop)` to hide bytes. Renderers redraw the transcript on edits, coalescing changes for 40 ms.

## Markdown limits

Emphasis and code spans stay on one line. Use paired `**`, `__`, `*`, `_`, `~~` or backticks. Avoid nesting. Fences require a closing line in the same region. Language colors depend on installed parsers and highlight queries.

Tables require outer pipes, matching indentation and equal column counts. Avoid tabs and escaped pipes. Alignment assumes Straps' `conceallevel=2` and `concealcursor=nc` in normal mode. Insert mode reveals source delimiters. Wide tables can wrap.

Override `StrapsRenderBold`, `StrapsRenderItalic`, `StrapsRenderStrike`, `StrapsRenderCode`, `StrapsRenderHeading` and `StrapsRenderTable` with `:highlight`.

## Test

From the parent of the `straps` and `straps-render.nvim` directories, with the Straps and Lua parsers installed, run `nvim --headless -u NONE -l straps-render.nvim/tests/run.lua`. Expect `straps-render tests passed`.
