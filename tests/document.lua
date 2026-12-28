return function(check)
  local parse = require('straps-render.document')
  local quote = parse({ '> 3. [x] first', 'lazy', '>', '>    second', '> 4. [ ] next' }, true)[1]
  local list = quote.children[1]
  local a, b = list.children[1], list.children[2]
  check('ordered list in quote', { list.ordered, list.start, list.tight }, { true, 3, false }, { true, 3, true })
  check('task values', { a.checked, b.checked }, { true, false }, { true, true })
  check('marker columns', { a.col, a.task_col, a.marker_stop }, { 2, 5, 8 }, { 2, 5, 7 })
  check('lazy continuation', a.children[1].source[2], { line = 2, col = 0, text = 'lazy' }, {})
  check('quote markers', quote.markers[2].line, 3, 2)
  check('continuation paragraph', a.children[2].first, 4, 3)
  local code = parse({ '>  ~~~lua', '>   a', '> ~~~', '', '\tfoo', '', '    bar', '' })
  local fence = code[1].children[1]
  check('code indentation', fence.literal, ' a\n', 'a\n')
  check('code boundaries', { fence.fenced, fence.closed, fence.info, fence.last }, { true, true, 'lua', 3 }, {})
  check('indented blanks', code[2].literal, 'foo\n\nbar\n', 'foo\nbar\n')
  check('partial code', parse({ '```', '```x' })[1].closed, false, true)
  check('tab after quote', parse({ '>\t\tfoo' })[1].children[1].literal, '  foo\n', 'foo\n')
  local html = parse({ '<SCRIPT>', '', '*x*', '</script>', '# text ##' }, true)
  check('inert raw block', html[1].filtered, '&lt;SCRIPT>\n\n*x*\n&lt;/script>\n', html[1].literal)
  check('closing hashes', html[2].source[1].text, 'text', 'text ##')
  check('complete tag', parse({ '<span class="x">', 'text' })[1].kind, 'html', 'paragraph')
  check('tag cannot interrupt', parse({ 'text', '<span>' })[1].last, 2, 1)
  local heading = parse({ '[ref]: /url', 'title', '---' })[1]
  check('definition before setext', { heading.first, heading.last, heading.level }, { 2, 3, 2 }, { 1, 3, 2 })
  check('rule interrupts list', parse({ '- one', '* * *' })[2].kind, 'rule', 'list')
  local lines = { '> a | b', '> :- | -:', '> 界\\|x | y', '> z' }
  local grid = parse(lines, true)[1].children[1]
  check('table alignment', grid.align, { 'left', 'right' }, { 'left', false })
  local prose = parse({ 'text', '| h |', '|---|' }, true)
  check('table after prose', prose[1].last, 1, 2)
  check('table starts at header', prose[2].first, 2, 1)
  check('quote includes blank marker', parse({ '> text', '>' })[1].last, 2, 1)
  check('escaped pipe columns', grid.rows[3].pipes, { 9 }, { 6, 9 })
  check('trimmed cell column', grid.rows[3][2].source[1].col, 11, 10)
  check('padded row', grid.rows[4][2].source[1].text, '', 'z')
  check('no table extension', parse(lines, false)[1].children[1].kind, 'paragraph', 'table')
end
