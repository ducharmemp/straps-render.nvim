# Contributing to straps-render.nvim

## Run the tests

The tests load Straps from the sibling `straps` checkout, because `tests/run.lua` puts `straps` on 'runtimepath'. Build the Straps parser into that checkout as `straps/parser/straps.so` first, with the commands in `:help straps-parser` run from the `straps` directory. Neovim bundles the Lua parser.

1. Change to the directory that holds both the `straps` and `straps-render.nvim` checkouts.
2. Run `nvim --headless -u NONE -l straps-render.nvim/tests/run.lua`.
3. Check that the output ends with `straps-render tests passed`. The same line starts with `straps-render: failure: straps-render.nvim/tests/decorations.lua:87: intentional test failure`. That message is expected output: the test raises the error inside a renderer to check the cleanup after a failed render.

From the repository root, `nix flake check path:. --no-write-lock-file` builds the parser and runs the same file against the Straps revision in `flake.lock`. `.github/workflows/ci.yml` runs `nix flake check` on each push and pull request.

The `tests-nightly` check runs the same tests on the Neovim nightly that `flake.lock` pins, on every system except `x86_64-darwin`. A weekly CI run uses the newest nightly.

## Run the benchmark

1. From the same directory, run `nvim --headless -u NONE -l straps-render.nvim/tests/bench.lua`.
2. Check for twelve rows of median and 95th-percentile times in milliseconds.

What the rows measure:

- `off` measures core and Markdown rendering without extension callbacks.
- `hooks` adds header and fold callbacks.
- `blocks` also adds a custom block renderer.
- `sections` also adds a section that owns every user message.

The benchmark takes 21 samples after three warmups. `cold attach` times attachment after a detach clears the Markdown cache. `full+3 folds` times core rendering, a full refresh with the cache populated and three fold summaries. Streaming measures one append through creation of its Markdown extmark, including the 40 ms timer. Targeted timings measure extmark updates without screen painting.

## Documentation

Behavior changes go in `doc/straps-render.txt` in the same change. Change `README.md` only when the change alters the pitch, the requirements, the install steps, the quick start, the headline features or a data disclosure; the README holds no full option reference, limits or edge cases.
