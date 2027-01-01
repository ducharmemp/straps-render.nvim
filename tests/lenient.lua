return function(check)
  local api = vim.api
  local renderer = require('straps-render')
  local parse = require('straps-render.parse')
  local head, rule, row = '| One | Two |', '|---|---|', '| Long cell here content | Other long cell here |'
  local wide_head, wide_rule = '| One                    | Two                  |', '|────────────────────────|──────────────────────|'
  local source_row = { '| a | b |', '| c | d |', '| e | f |' }

  local function tables(lines, options)
    local found = {}
    for _, element in ipairs(parse({ lines = lines, range = { 0, 0 } }, options or { tables = true, headings = true })) do
      if element.kind == 'table' then found[#found + 1] = element end
    end
    return found
  end
  local function extents(lines, options)
    return vim.tbl_map(function(element)
      local separators = {}
      for _, r in ipairs(element.rows) do if r.separator then separators[#separators + 1] = r.row end end
      return { element.range[1], element.range[3], separators }
    end, tables(lines, options))
  end

  for label, case in pairs({
    ['strict table'] = { { head, rule, row }, { { 0, 2, { 1 } } } },
    ['blank line before the separator'] = { { head, '', rule, row }, { { 0, 3, { 2 } } } },
    ['blank line after the separator'] = { { head, rule, '', row }, { { 0, 3, { 1 } } } },
    ['blank line between rows'] = { { head, rule, row, '', row }, { { 0, 4, { 1 } } } },
    ['two blank lines between rows'] = { { head, rule, row, '', '', row }, { { 0, 2, { 1 } } } },
    ['row with other cell count after a blank line'] = { { head, rule, row, '', '| a | b | c |' }, { { 0, 2, { 1 } } } },
    ['two tables with a blank line between'] = { { head, rule, row, '', head, rule, row }, { { 0, 2, { 1 } }, { 4, 6, { 5 } } } },
    ['two tables, the second with an irregular separator'] = { { head, rule, row, '', head, '|===|', row }, { { 0, 2, { 1 } }, { 4, 6,
      { 5 } } } },
    ['no separator'] = { source_row, { { 0, 2, {} } } },
    ['no separator, other cell counts'] = { { '| a | b |', '| c | d | e |' }, {} },
    ['separator in the third row'] = { { '| a | b |', '| c | d |', '|---|---|', '| e | f |' }, { { 0, 3, { 2 } } } },
    ['dashes as data after a separator in the third row'] = { { '| a | b |', '| c | d |', '|---|---|', '|--|--|' }, { { 0, 3, { 2 } } } },
    ['indented row after a blank line'] = { { head, rule, row, '', '    ' .. row }, { { 0, 2, { 1 } } } },
    ['separator outside the quote of its header'] = { { '> ' .. head, rule, row }, {} },
    ['two tables, the second with a blank line before its separator'] = { { head, rule, row, '', head, '', rule, row },
      { { 0, 2, { 1 } }, { 4, 7, { 6 } } } },
    ['separator after two rows and a blank line'] = { { '| a | b |', '| c | d |', '', '|---|---|', '| e | f |' }, { { 0, 4, { 3 } } } },
    ['outside a list item, blank line between rows'] = { { '- Item:', head, rule, row, '', row }, { { 1, 5, { 2 } } } },
    ['outside a list item, blank line before the separator'] = { { '- Item:', head, '', rule, row }, { { 1, 4, { 3 } } } },
    ['outside a list item, blank line after the separator'] = { { '- Item:', head, rule, '', row, row }, { { 1, 5, { 2 } } } },
    ['two dashes and an empty cell as data'] = { { '| flag | note |', '| -- | |', '| -v | verbose |' }, { { 0, 2, {} } } },
    ['one row'] = { { head }, {} },
    ['one cell in each row'] = { { '| a', '| b' }, {} },
    ['rows with a blank line and no separator'] = { { '| a | b |', '', '| c | d |' }, {} },
    ['separator with fewer columns'] = { { head, '|---|', row }, { { 0, 2, { 1 } } } },
    ['separator with more columns'] = { { head, '|---|---|---|', row }, { { 0, 2, { 1 } } } },
    ['separator with plus signs'] = { { head, '|---+---|', row }, { { 0, 2, { 1 } } } },
    ['separator with equals signs'] = { { head, '|===|===|', row }, { { 0, 2, { 1 } } } },
    ['separator with em dashes'] = { { head, '|——|——|', row }, { { 0, 2, { 1 } } } },
    ['dashes as data'] = { { head, rule, '| - | - |' }, { { 0, 2, { 1 } } } },
    ['outside a list item'] = { { '- Item:', head, rule, row }, { { 1, 3, { 2 } } } },
    ['header on a list marker'] = { { '- ' .. head, rule, row }, { { 0, 2, { 1 } } } },
    ['rows indented 4'] = { { head, '    ' .. rule, '    ' .. row }, { { 0, 2, { 1 } } } },
    ['all indented 4'] = { { '    ' .. head, '    ' .. rule, '    ' .. row }, {} },
    ['in a fence'] = { { '```', head, '|---|', row, '```' }, {} },
    ['text below'] = { { head, rule, row, 'Text.' }, { { 0, 2, { 1 } } } },
    ['text below without a separator'] = { { '| a | b |', '| c | d |', 'x | y' }, { { 0, 1, {} } } },
    ['in a quote'] = { { '> ' .. head, '>', '> ' .. rule, '> ' .. row }, { { 0, 3, { 2 } } } },
    ['shell commands of other lengths'] = { { '| grep a', '| sort | uniq' }, {} },
  }) do
    check(label, extents(case[1]), case[2], { false })
  end
  check('tables option', extents({ head, '|---|', row }, {}), {}, { false })
  check('strict parser', #require('straps-render.document')({ head, '|---|', row }, true), 1, 2)
  check('strict parser keeps a paragraph', require('straps-render.document')({ head, '|---|', row }, true)[1].kind, 'paragraph', 'table')
  check('alignment of an irregular separator', tables({ head, '|:==|==:|==|', row })[1].align, { 'left', 'right' }, { 'left' })

  local function texts(lines, at)
    return vim.tbl_map(function(cell) return vim.trim(cell.text) end, tables(lines)[1].rows[at].cells)
  end
  check('pipe in inline code', texts({ head, rule, '| `a | b` | c |' }, 3), { 'a | b', 'c' }, { '`a', 'b`' })
  check('pipe in double backticks', texts({ head, rule, '| ``a | ` | b`` | c |' }, 3), { 'a | ` | b', 'c' }, {})
  check('pipe in inline code of the header', texts({ '| `a | b` | c |', rule, row }, 1), { 'a | b', 'c' }, {})
  check('pipe in inline code of the header above an irregular separator', texts({ '| `a | b` | c |', '|===|===|', row }, 1), { 'a | b', 'c' }, {})
  local many = {}
  for _ = 1, 20 do vim.list_extend(many, { '| a | b |', '|---|---|', '| c | d |', '' }) end
  local restart_data = { refs = {}, defined = 0 }
  require('straps-render.document')(many, true, restart_data, true)
  check('restart line in the last of many tables', restart_data.restarts[79], 77, 1)
  check('unclosed backtick', texts({ head, rule, '| `a | b | c |' }, 3), { '`a', 'b' }, { '`a | b', 'c' })
  check('code without extra cells splits as in GFM', texts({ head, rule, '| `a | b` |' }, 3), { '`a', 'b`' }, { 'a | b', '' })

  local buf, outer, columns = api.nvim_create_buf(false, true), api.nvim_get_current_buf(), vim.o.columns
  api.nvim_set_current_buf(buf)
  vim.bo[buf].filetype = 'straps'
  vim.treesitter.start(buf, 'straps')
  local level, cursor = vim.wo.conceallevel, vim.wo.concealcursor
  vim.wo.conceallevel, vim.wo.concealcursor = 2, 'nc'
  local function screen(width, lines)
    vim.o.columns = width
    renderer.detach(buf)
    api.nvim_buf_set_lines(buf, 0, -1, false, vim.list_extend({ '%%[straps:assistant]%%' }, lines))
    renderer.attach(buf)
    api.nvim_win_set_cursor(0, { 1, 0 })
    vim.cmd('redraw!')
    local result = {}
    for y = 2, 10 do
      local cells = {}
      for x = 1, width do cells[x] = vim.fn.screenstring(y, x) end
      result[#result + 1] = (table.concat(cells):gsub('%s+$', ''))
    end
    while result[#result] == '' or result[#result] == '~' do table.remove(result) end
    return result
  end
  if vim.fn.has('nvim-0.13') == 1 then
    for label, separator in pairs({ fewer = '|---|', more = '|---|---|---|', plus = '|---+---|', equals = '|===|===|',
      dashes = '|———|———|' }) do
      check('drawn separator: ' .. label, screen(60, { head, separator, row }), { wide_head, wide_rule, row }, {})
    end
    check('wrapped with an irregular separator', screen(30, { head, '|===|', row }), { '| One         | Two          |',
      '|─────────────|──────────────|',
      '| Long cell   | Other long   |', '| here        | cell here    |', '| content     |              |' }, {})
  end
  check('drawn without a separator', screen(60, { head, row }), { wide_head, row }, { head, row })
  check('drawn with indented rows', screen(60, { head, '    ' .. rule, '    ' .. row }),
    { '    ' .. wide_head, '    ' .. wide_rule, '    ' .. row }, {})
  check('drawn outside a list item', screen(60, { '- Item:', head, rule, row }), { '- Item:', wide_head, wide_rule, row }, {})
  check('drawn with text below', screen(60, { head, rule, row, 'Text.' }), { wide_head, wide_rule, row, 'Text.' }, {})
  vim.wo.conceallevel = 0
  check('irregular separator without concealing', screen(60, { head, '|===|', row })[2], '|===|', wide_rule)

  vim.wo.conceallevel, vim.wo.concealcursor, vim.o.columns = level, cursor, columns
  api.nvim_set_current_buf(outer)
  api.nvim_buf_delete(buf, { force = true })
end
