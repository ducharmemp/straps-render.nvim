Renderer contributors run all 680 published examples with `nvim --clean --headless -l tests/corpus.lua` from `straps-render.nvim`. Expect `0 of 680 failed`. The regular suite runs the same byte comparisons.

- `commonmark.json` contains John MacFarlane's [CommonMark 0.31.2 examples](https://spec.commonmark.org/0.31.2/spec.json). The runner disables GFM for examples 1–652.
- `gfm.html` contains GitHub's [GitHub Flavored Markdown 0.29-gfm specification](https://github.github.com/gfm/), based on John MacFarlane's CommonMark specification. The runner extracts the two code columns from examples 198–205, 279–280, 491–493, 622–635 and 657. It removes space markers and decodes HTML escaping before comparison.

Check `gfm.html` with `sha256sum tests/fixtures/gfm.html` from `straps-render.nvim`. Expect `b153d814fdfc8624bb6da7449162c1cd707a637f7d1c1b636eb44b9cf63fa220`.

Both specifications use the [Creative Commons Attribution-ShareAlike 4.0 International license](https://creativecommons.org/licenses/by-sa/4.0/). Retain attribution and the license when sharing the examples.

`lua/straps-render/inline/characters.json` contains Python's `html.entities.html5` entries with the final semicolon removed from each terminated name. It also contains Unicode 16.0.0 nonidentity `str.casefold()` mappings and code points in `unicodedata` categories P and S. The renderer reads the file without Python.
