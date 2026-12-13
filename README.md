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

`ctx.buf` identifies the buffer. Use `ctx:mark(row, col, opts)` for native extmark options, `ctx:text(row, col, chunks)` for virtual text, `ctx:lines(row, lines, above)` for virtual lines and `ctx:conceal(row, col, stop)` to hide bytes.

The renderer groups edits for 40 ms. Markdown redraws from the message marker preceding the earliest edit through the end of the buffer. A draft edit redraws the draft. Custom `render` callbacks still receive the whole transcript. Header and fold callbacks alone require no extra block scan. Run `:StrapsRenderRefresh` to repaint every region.

## Decorate headers and folds

Extension authors can register `header` or `fold` without a `render` callback. These hooks require a Straps checkout with `straps.ui.add_decorator`. Leave the standard `fn.render` in place.

```lua
local draft
require('straps-render').register('labels', {
  header = function(info, chunks, handle)
    if info.kind == 'draft' then
      draft = handle
      table.insert(chunks, { ' ✎', 'Title' })
      return chunks
    end
  end,
  fold = function(info, chunks)
    if info.kind == 'tool_use' then
      chunks[2][2] = 'Title'
      return chunks
    end
  end,
})
```

Check the draft for a pencil and close a tool fold to check its color. `info` includes `buf`, zero-based `row`, `kind` and available `attrs`. Fold callbacks receive `info.width`. Each callback receives the previous callback's chunks in registration order. Return a replacement list of `{text, group}` pairs or `nil` to leave the result intact.

After changing animation state, call `draft:redraw()` from a scheduled callback. The handle recomputes one header from its original chunks. Stop using the handle when it returns `false`. Text edits, core redraws and external header rewrites can invalidate it. Save the next handle during `header`.

## Update a persistent mark

In `render(block, ctx)`, call `local h = ctx:persist('status', row, col, opts)` with extmark options. Use each string key once per renderer and buffer per pass. Repeat the key on the next pass to retain the handle at the new position. `h:update(opts)` replaces the options at the current position without running other renderers. Check its return value. Omission on the next pass, disabling the renderer or detaching the buffer makes updates return `false`.

## Markdown limits

Emphasis and code spans stay on one line. Use paired `**`, `__`, `*`, `_`, `~~` or backticks. Avoid nesting. Fences require a closing line in the same region. Language colors depend on installed parsers and highlight queries.

Tables require outer pipes, matching indentation and equal column counts. Avoid tabs and escaped pipes. Alignment assumes Straps' `conceallevel=2` and `concealcursor=nc` in normal mode. Insert mode reveals source delimiters. Wide tables can wrap.

Override `StrapsRenderBold`, `StrapsRenderItalic`, `StrapsRenderStrike`, `StrapsRenderCode`, `StrapsRenderHeading` and `StrapsRenderTable` with `:highlight`.

## Test

From the parent of the `straps` and `straps-render.nvim` directories, with the Straps and Lua parsers installed, run `nvim --headless -u NONE -l straps-render.nvim/tests/run.lua`. Expect `straps-render tests passed`.

Run `nvim --headless -u NONE -l straps-render.nvim/tests/bench.lua` from the same directory. Check for nine rows of median and 95th-percentile times in milliseconds. `off` measures core and Markdown rendering without extension callbacks. `hooks` adds header and fold callbacks. `blocks` also adds a custom block renderer. The benchmark uses 21 samples after three warmups. Each full pass includes three fold summaries. Streaming measures one append through creation of its Markdown extmark, including the 40 ms timer. Targeted timings measure extmark updates without screen painting.
