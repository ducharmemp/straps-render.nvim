# straps-render.nvim

Read Markdown links, nested lists, task lists, tables and code blocks in Straps transcripts. Edit and yank the Markdown source. An extension for [Straps](https://github.com/ducharmemp/straps).

The agent writes Markdown into the session buffer:

```text
**3 tests** failed in `lexer.lua`.
| file | fails |
|---|---|
| lexer.lua | 3 |
```

With straps-render.nvim, Normal mode shows the same lines with the `**` and backtick markers hidden, "3 tests" in bold, `lexer.lua` in the code color and the table columns aligned:

```text
3 tests failed in lexer.lua.
| file      | fails |
|───────────|───────|
| lexer.lua | 3     |
```

On Neovim 0.13 or newer, a table wider than the window wraps inside its cells. Tables with common mistakes, such as a missing separator row, are drawn as tables too. Replies read like formatted text, and the buffer still holds the Markdown source, so editing, yanking and sending work on the original text. Fenced code blocks take the colors of their language, and `yiC` copies the code without its fences. straps-eyecandy requires this extension.

straps-render.nvim makes no network requests of its own. The extension sends nothing itself. It adds three entries to the Straps registry, and Straps sends their names, descriptions or source to your session's provider when the agent calls `registry_list` or `registry_get`. The extension draws in the session buffer and maps `iC` and `aC` there; it does not change the text. See `:help straps-render-data`.

## Requirements

Neovim 0.12 or newer, Straps, and the Straps tree-sitter parser (the compiled grammar Neovim uses to parse the session buffer); see [Standalone install](#standalone-install) for when to build it.

## Install

Included in [straps-suite](https://github.com/ducharmemp/straps-suite) as `extensions.render`.

## Quick start

Open a new session, type `**bold**` in your message and move the cursor to another line. The asterisks disappear and the word shows in bold. Run `:StrapsRenderDisable` to see the source with Neovim's tree-sitter Markdown highlighting, and `:StrapsRenderEnable` to turn rendering back on.

## Standalone install

Call `setup()` before you open the first session. If render-markdown.nvim is installed, remove `straps` from its `file_types`.

lazy.nvim:

```lua
{ 'ducharmemp/straps-render.nvim', lazy = false, dependencies = { 'ducharmemp/straps' }, main = 'straps-render', opts = {} }
```

Keep your Straps spec with its `setup()` call; lazy.nvim runs it before this extension's setup.

vim.pack (requires Neovim 0.12):

```lua
vim.pack.add({ 'https://github.com/ducharmemp/straps', 'https://github.com/ducharmemp/straps-render.nvim' })
require('straps').setup()
require('straps-render').setup()
```

After lazy.nvim or vim.pack installs the plugins, build the Straps tree-sitter parser, which straps-render.nvim needs (`:help straps-parser`). Skip this step if your Straps lazy.nvim spec has the `build` line from the [Straps README](https://github.com/ducharmemp/straps#install) or you install Straps' Nix package; both provide the parser. Otherwise:

1. Print the Straps plugin directory: `:echo globpath(&packpath, 'pack/*/*/straps')` (vim.pack) or `:echo stdpath('data') .. '/lazy/straps'` (lazy.nvim).
2. In that directory, run:
   ```sh
   mkdir -p parser
   cc -shared -fPIC -O2 -I tree-sitter-straps/src tree-sitter-straps/src/parser.c -o parser/straps.so
   ```
3. Restart Neovim. `:checkhealth straps` reports the parser as available. Repeat these steps after each Straps update, because the grammar can change.

Nixvim: the repository has no Nixvim module. Add the inputs `inputs.straps.url = "github:ducharmemp/straps";` and `inputs.straps-render = { url = "github:ducharmemp/straps-render.nvim"; flake = false; };`, then in a Nixvim module with `inputs` and `pkgs` in scope:

```nix
{
  imports = [ inputs.straps.nixvimModules.default ];
  plugins.straps.enable = true;
  extraPlugins = [ (pkgs.vimUtils.buildVimPlugin {
    pname = "straps-render.nvim";
    version = inputs.straps-render.shortRev;
    src = inputs.straps-render;
  }) ];
  extraConfigLua = ''
    require('straps-render').setup()
  '';
}
```

## Configuration

Each Markdown feature is on by default. Turn one off in `setup()`:

```lua
require('straps-render').setup({
  renderers = { markdown = { code_blocks = false } },
})
```

To change how tables, code blocks or headings are drawn, redefine their functions in the Straps registry: `:help straps-render-redefine`.

See `:help straps-render` for every option, the highlight groups and the Markdown limits.

## Documentation

`:help straps-render` covers the commands, options, text objects, highlight groups, Markdown limits and troubleshooting. `:help straps-render-api` describes the Lua API for extension authors who add their own renderers.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for the test and benchmark commands.

## License

MIT. See [LICENSE](LICENSE).
