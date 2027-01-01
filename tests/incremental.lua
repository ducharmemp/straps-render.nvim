local fixtures = vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')) .. '/fixtures/'

return function(check)
  local api = vim.api
  local renderer = require('straps-render')
  local buf = api.nvim_create_buf(false, true)
  local ns = api.nvim_create_namespace('straps-render:markdown')
  local function replace(first, last, lines)
    api.nvim_buf_set_lines(buf, first, last, true, lines)
  end
  replace(0, -1, {
    '%%[straps:user]%%', '**prefix**', '%%[straps:assistant]%%', '*history*',
    '%%[straps:user]%%', 'question', '%%[straps:assistant]%% **answer**', 'plain',
    '```lua', 'local x = 1', '```', '| a | b |', '|---|---|', '| wide | x |',
    '%%[straps:tool_result]%% {}', '**ignored**', '%%[straps:draft]%%', '*draft*', '**tail**',
  })
  vim.bo[buf].filetype = 'straps'
  vim.treesitter.start(buf, 'straps')
  renderer.attach(buf)

  local function marks(target)
    return api.nvim_buf_get_extmarks(target or buf, ns, 0, -1, { details = true })
  end
  local function prefix()
    local ids = {}
    for _, m in ipairs(marks()) do
      if m[2] == 1 then ids[#ids + 1] = m[1] end
    end
    table.sort(ids)
    return ids
  end
  local function normalized(target)
    local result = {}
    for _, m in ipairs(marks(target)) do
      result[#result + 1] = vim.inspect({ m[2], m[3], m[4] }, { newline = '', indent = '' })
    end
    table.sort(result)
    return result
  end
  local function has(row, style)
    for _, m in ipairs(marks()) do
      if m[2] == row and m[4].hl_group == 'StrapsRender' .. style then return true end
    end
    return false
  end
  local function timed(label, edit)
    local sentinel = api.nvim_buf_set_extmark(buf, ns, 1, 0, { id = 1000000 })
    local ids = prefix()
    edit()
    local settled = false
    vim.defer_fn(function() settled = true end, 90)
    check(label .. ' timer', vim.wait(1000, function() return settled end, 5), true, false)
    local preserved = prefix()
    api.nvim_buf_del_extmark(buf, ns, sentinel)
    local actual = normalized()
    renderer.detach(buf)
    renderer.attach(buf)
    check(label .. ' prefix IDs', preserved, ids, prefix())
    check(label .. ' full refresh', actual, normalized(), {})
  end

  local inline = require('straps-render.inline')
  local parse, calls = inline.parse, 0
  inline.parse = function(...)
    calls = calls + 1
    return parse(...)
  end
  local before = normalized()
  renderer.refresh(buf)
  check('reuse unchanged messages', calls, 0, 1)
  check('warm marks', normalized(), before, {})
  replace(1, 2, { '*edited*' })
  renderer.refresh(buf)
  check('parse edited message alone', calls, 1, 0)
  check('replace cached style', has(1, 'Italic'), true, false)
  replace(1, 2, { '**prefix**' })
  renderer.detach(buf)
  calls = 0
  renderer.attach(buf)
  inline.parse = parse
  check('detach discards cache', calls > 1, true, false)
  check('prefix rendered', has(1, 'Bold'), true, false)
  timed('draft edit', function() replace(17, 18, { '~~draft~~' }) end)
  check('draft strike', has(17, 'Strike'), true, false)
  timed('coalesced edits', function()
    replace(17, 18, { '**first**' })
    replace(7, 8, { '*earlier*' })
    replace(17, 18, { '*last*' })
    check('burst deferred', has(7, 'Italic'), false, true)
  end)
  check('earliest dirty block', has(7, 'Italic'), true, false)
  check('last burst edit', has(17, 'Italic'), true, false)
  check('closed fence', has(8, 'Code'), true, false)
  timed('split fence with marker', function() replace(9, 9, { '%%[straps:tool_result]%% {}' }) end)
  check('split keeps open fence', has(8, 'Code'), true, false)
  check('tool body loses code', has(10, 'Code'), false, true)
  timed('delete marker', function() replace(9, 10, {}) end)
  check('merged fence', has(8, 'Code'), true, false)
  api.nvim_buf_call(buf, function() vim.cmd('let &l:undolevels = &l:undolevels') end)
  timed('delete closing fence', function() replace(10, 11, {}) end)
  check('open fence keeps code', has(8, 'Code'), true, false)
  check('open fence absorbs table', has(10, 'Table'), false, true)
  timed('undo fence deletion', function()
    api.nvim_buf_call(buf, function() vim.cmd('silent undo') end)
  end)
  check('undo restores table', has(11, 'Table'), true, false)
  timed('resize table', function() replace(13, 14, { '| much wider | x |' }) end)
  timed('break table', function() replace(12, 13, { 'plain' }) end)
  check('remove stale header', has(11, 'Table'), false, true)
  timed('delete EOF', function() replace(18, -1, {}) end)
  timed('delete draft marker', function() replace(16, 17, {}) end)
  check('restored draft marker', api.nvim_buf_get_lines(buf, 16, 17, true), { '%%[straps:draft]%%' }, { '*last*' })
  check('draft after restored marker', has(17, 'Italic'), true, false)
  timed('delete draft marker without restoration', function()
    replace(16, 17, {})
    vim.bo[buf].modifiable = false
  end)
  vim.bo[buf].modifiable = true
  check('markerless draft', api.nvim_buf_get_lines(buf, 16, 17, true), { '*last*' }, { '%%[straps:draft]%%' })
  check('draft after tool result', has(16, 'Italic'), true, false)
  timed('edit markerless draft', function() replace(16, 17, { '**draft**' }) end)
  check('markerless draft bold', has(16, 'Bold'), true, false)
  timed('forward reference', function() replace(6, 9, { '%%[straps:assistant]%% [read][id]', '', '[id]: /guide' }) end)
  check('reference on marker', has(6, 'Link'), true, false)
  timed('split reference', function() replace(7, 8, { '%%[straps:user]%%' }) end)
  check('separate message', has(6, 'Link'), false, true)
  timed('join reference', function() replace(7, 8, { '' }) end)
  check('restored reference', has(6, 'Link'), true, false)
  timed('replace link', function() replace(6, 7, { '%%[straps:assistant]%% [partial](' }) end)
  check('partial destination', has(6, 'Link'), false, true)
  local function limit(label, lines)
    renderer.detach(buf)
    lines[#lines + 1] = '%%[straps:draft]%%'
    lines[#lines + 1] = ''
    replace(0, -1, lines)
    renderer.attach(buf)
    local cold = normalized()
    local misses = {}
    inline.parse = function(text, ...)
      misses[#misses + 1] = text
      return parse(text, ...)
    end
    renderer.refresh(buf)
    inline.parse = parse
    check(label .. ' overflow', misses, { '**overflow**' }, {})
    check(label .. ' marks', normalized(), cold, {})
  end
  local messages = {}
  for i = 1, 2048 do messages[i] = '%%[straps:user]%% plain' end
  messages[2049] = '%%[straps:user]%% **overflow**'
  limit('message limit', messages)
  limit('byte limit', { '%%[straps:user]%%', ('a'):rep(256 * 1024), '%%[straps:user]%% **overflow**' })
  api.nvim_buf_delete(buf, { force = true })

  local live, fresh = api.nvim_create_buf(false, true), api.nvim_create_buf(false, true)
  for _, target in ipairs({ live, fresh }) do
    vim.bo[target].filetype = 'straps'
    vim.treesitter.start(target, 'straps')
  end
  local function reset(lines)
    renderer.detach(live)
    api.nvim_buf_set_lines(live, 0, -1, true, lines)
    renderer.attach(live)
  end
  local function open(marker_text)
    local lines = { '%%[straps:user]%%', '**q**', marker_text and '%%[straps:assistant]%% ' or '%%[straps:assistant]%%' }
    if not marker_text then lines[#lines + 1] = '' end
    local row = #lines - 1
    reset(vim.list_extend(lines, { '%%[straps:draft]%%', '*d*' }))
    return row
  end
  local function batch(edit)
    local defer, queued = vim.defer_fn, {}
    vim.defer_fn = function(fn) queued[#queued + 1] = fn end
    local ok, err = pcall(edit)
    vim.defer_fn = defer
    assert(ok, err)
    for _, fn in ipairs(queued) do fn() end
  end
  local function append(row, chunk)
    local col = #api.nvim_buf_get_lines(live, row, row + 1, true)[1]
    api.nvim_buf_set_text(live, row, col, row, col, chunk)
  end
  local function matches(label)
    renderer.detach(fresh)
    api.nvim_buf_set_lines(fresh, 0, -1, true, api.nvim_buf_get_lines(live, 0, -1, true))
    renderer.attach(fresh)
    check(label, normalized(live), normalized(fresh), { false })
  end
  local function stream(label, text, size, marker_text)
    local row = open(marker_text)
    for pos = 1, #text, size do
      local chunk = vim.split(text:sub(pos, pos + size - 1), '\n', { plain = true })
      batch(function() append(row, chunk) end)
      row = row + #chunk - 1
      matches(('stream %s, %d bytes at %d, %s'):format(label, size, pos, marker_text and 'text on marker line' or 'marker alone'))
    end
  end
  for _, case in ipairs({
    { 'open list', '- item *a\nlazy a*\n  cont\n\n- next\n1. x\n\n   > q\n   lazy\n2. y\n' },
    { 'open fence', '- a\n  ```lua\n  local x = 1\n\n  local y = 2\n  ```\n- b\n\n```\ntop\n```\nend *e*\n' },
    { 'setext heading', 'Title *t*\n===\n\npara\nsecond\n---\n\n[r]: /u\n===\n\nx\n' },
    { 'table', '| a | b |\n|---|:-:|\n| **x** | `y` |\n| z |\n\ntext\nline two  \n| h | i |\n|---|---|\n| 1 | 2 |\nafter\n' },
    { 'HTML block', '<div>\n*a*\n\n*b*\n</div>\n\npara\n<!-- c\n*still*\n\n--> tail\n*y*\n' },
    { 'table in list item', '- item\n\n  | a | b |\n  |---|:-:|\n  | **x** | `y` |\n  | z |\n\n  after *t*\n- next\n' },
    { 'table header on a lazy line in a block quote', '> q\n| a | b |\n> |---|---|\n> | **x** | 2 |\n\nafter *t*\n' },
    { 'table with blank lines', '| a | b |\n\n|---|---|\n\n| **x** | y |\n\n| h | i |\n|---|---|\n| 1 | 2 |\n\n\n| 3 | 4 |\nafter\n' },
    { 'unindented table with blank lines below a list item', '- item\n| a | b |\n\n|---|---|\n| **x** | y |\n\n| z | w |\n\n| c | d |\n\n|===|\n| 1 | 2 |\n- next\n' },
    { 'table without a separator', 'text\n| a | b |\n| **x** | y |\n|---|---|\n| z | w |\nafter *t*\n' },
    { 'table with an irregular separator', '- item\n| a | b |\n|===|\n| `x | y` | z |\nafter *t*\n\n- | c | d |\n|---|\n| 1 | 2 |\n' },
    { 'definition after use', 'see [foo] and [bar][] x\n\n[foo]: /u "ti\ntle"\n\n[bar]: /b "t" junk\n\n[foo] again\n' },
  }) do
    for _, size in ipairs({ 1, 3, 7 }) do
      stream(case[1], 'intro *x*\n\n' .. case[2], size, false)
      stream(case[1], 'intro *x*\n\n' .. case[2], size, true)
    end
  end
  stream('unterminated title', 'see [foo]\n\n[foo]: /u "ti tle\n\nmore', 1, false)
  stream('unterminated title', 'see [foo]\n\n[foo]: /u "ti tle\n\nmore', 1, true)

  local function ids(first, last)
    local result = {}
    for _, m in ipairs(marks(live)) do
      if m[2] >= first and m[2] <= last then result[#result + 1] = m[1] end
    end
    table.sort(result)
    return result
  end
  local message = { '%%[straps:user]%%', '**q**', '%%[straps:assistant]%%', 'one *a*', '', 'two **b**', '', 'three', '%%[straps:draft]%%',
    '*d*' }
  reset(message)
  local closed = ids(3, 5)
  batch(function() append(7, { ' *c*' }) end)
  local kept = ids(3, 5)
  matches('append to open paragraph')
  batch(function() api.nvim_buf_set_lines(live, 3, 4, true, { 'one *a*' }) end)
  check('append keeps marks above the open paragraph', kept, closed, ids(3, 5))
  reset(message)
  local initial, after = ids(3, 5), {}
  for i = 1, 3 do
    batch(function() append(5 + 2 * i, { ' more', '', 'next *' .. i .. '*' }) end)
    after[i] = ids(3, 5)
  end
  matches('three appends that add lines')
  batch(function() api.nvim_buf_set_lines(live, 3, 4, true, { 'one *a*' }) end)
  check('second append that adds lines keeps marks above the open paragraph', after[2], initial, ids(3, 5))
  check('third append that adds lines keeps marks above the open paragraph', after[3], initial, ids(3, 5))
  reset(message)
  batch(function()
    api.nvim_buf_set_lines(live, 5, 6, true, { 'two **b**' })
    append(7, { ' *c*' })
  end)
  matches('replace closed paragraph with equal text, then append')
  reset({ '%%[straps:user]%%', 'q', '%%[straps:assistant]%%', 'see [foo]', '', '[foo]: /u', 'x', '%%[straps:draft]%%', 'd' })
  batch(function() api.nvim_buf_set_lines(live, 5, 6, true, {}) end)
  matches('delete definition below its use')
  reset(message)
  batch(function() api.nvim_buf_set_lines(live, 5, 6, true, { 'two plain' }) end)
  matches('edit closed paragraph')
  batch(function() api.nvim_buf_set_lines(live, 5, 6, true, { 'two **b**' }) end)
  matches('restore closed paragraph')
  reset({ '%%[straps:user]%%', '**q**', '%%[straps:assistant]%% one *a*', '', 'two', '%%[straps:draft]%%', '*d*' })
  batch(function() api.nvim_buf_set_lines(live, 2, 3, true, { '%%[straps:user]%% one *a*' }) end)
  matches('marker of another width')
  reset(message)
  batch(function() append(7, { ' *c*' }) end)
  batch(function() append(9, { ' x' }) end)
  closed = ids(3, 5)
  batch(function() append(7, { ' *e*' }) end)
  kept = ids(3, 5)
  matches('append after a draft edit')
  batch(function() api.nvim_buf_set_lines(live, 3, 4, true, { 'one *a*' }) end)
  check('append after a draft edit keeps marks above the open paragraph', kept, closed, ids(3, 5))
  reset({ '%%[straps:user]%%', 'q', '%%[straps:assistant]%%', 'one *a*', '', 'two', '%%[straps:user]%%', '**second**',
    '%%[straps:draft]%%', '*d*' })
  for _, edit in ipairs({ { 'assistant message', 5 }, { 'draft', 9 }, { 'second user message', 7 }, { 'draft again', 9 },
    { 'first user message', 1 }, { 'assistant message again', 5 } }) do
    batch(function() append(edit[2], { ' *x*' }) end)
    matches('edits that begin in different messages: ' .. edit[1])
  end

  local head, tail = { '%%[straps:user]%%', 'q', '%%[straps:assistant]%%', 'intro', '' }, { '%%[straps:draft]%%', 'd' }
  local function transcript(...)
    return vim.list_extend(vim.list_extend(vim.deepcopy(head), { ... }), tail)
  end
  for _, case in ipairs({
    { 'replace delimiter row', transcript('x *a', '| b* | c |', '|---|---|'), '| 1 | 2 |',
      function() api.nvim_buf_set_lines(live, 7, 8, true, { 'plain' }) end },
    { 'delete delimiter row and table row', transcript('x *a', '| b* | c |', '|---|---|'), '| 1 | 2 |',
      function() api.nvim_buf_set_lines(live, 7, 9, true, {}) end },
    { 'edit delimiter row in a draft', { '%%[straps:user]%%', 'q', '%%[straps:draft]%%', 'intro', '', 'x *a', '| b* | c |', '|---|---|' },
      '| 1 | 2 |', function() api.nvim_buf_set_text(live, 7, 0, 7, 1, { 'y' }) end },
    { 'replace delimiter row and table row with setext underline', transcript('Title', 'a | b', '---|---'), '1 | 2',
      function() api.nvim_buf_set_lines(live, 7, 9, true, { '===' }) end },
  }) do
    reset(case[2])
    batch(function() api.nvim_buf_set_lines(live, 8, 8, true, { case[3] }) end)
    matches('table header on a paragraph line, add table row before: ' .. case[1])
    batch(case[4])
    matches('table header on a paragraph line, ' .. case[1])
  end
  local function grow(label, body, added)
    reset(transcript(unpack(body)))
    for i, line in ipairs(added) do
      batch(function() api.nvim_buf_set_lines(live, #head + #body + i - 1, #head + #body + i - 1, true, { line }) end)
      matches(('table header %s, add line %d'):format(label, i))
    end
  end
  grow('indented 4 columns on a paragraph line', { 'x', '    | a | b |', '|---|---|' }, { '| 1 | 2 |', '| 3 | 4 |' })
  grow('indented by a tab on a paragraph line', { 'x', '\t| a | b |', '|---|---|' }, { '| 1 | 2 |' })
  grow('that is an ordered list item not numbered 1', { 'x', '2. a | b', '---|---' }, { '1 | 2' })
  grow('that is an inline HTML tag', { 'x', '<b>', '|---|' }, { '| 1 |' })
  grow('indented 4 columns, added line by line', { 'x' }, { '    | a | b |', '|---|---|', '| 1 | 2 |', '', 'after *z*' })
  grow('at column 0 on a paragraph line', { 'x', '| a | b |', '|---|---|' }, { '| 1 | 2 |' })

  local markdown, options = require('straps-render.markdown'), { tables = true, headings = true, code_blocks = true }
  local function parsed(cached, lines, opts)
    local block = { kind = 'assistant', lines = lines, range = { 5, 0, 4 + #lines, #lines[#lines] } }
    local ctx = { bindings = {}, options = opts or options }
    markdown.prepare(cached, ctx, 5, { block }, 4 + #lines)
    local restart_data = { refs = {}, defined = 0 }
    local full = require('straps-render.parse')(block, ctx.options, restart_data)
    return cached.cache.edited, restart_data, ctx.reused, full
  end
  local cached = {}
  parsed(cached, { 'x', '| a | b |', '|---|---|' })
  local _, _, header_reused = parsed(cached, { 'x', '| a | b |', '|---|---|', '| 1 | 2 |' })
  check('table header at column 0 on a paragraph line restarts at the header', header_reused.kept, 1, 0)
  for _, option in ipairs({ 'tables', 'headings' }) do
    local state, text = {}, { '# title', '', '| a | b |', '|---|---|' }
    local _, _, before = parsed(state, text)
    local _, _, after_change, full_parse = parsed(state, text, vim.tbl_extend('force', options, { [option] = false }))
    check('parse again after the ' .. option .. ' option changes', after_change.parsed, full_parse, before.parsed)
  end
  local inline_parse, tail_spans = inline.parse, 0
  inline.parse = function(...)
    tail_spans = tail_spans + 1
    return inline_parse(...)
  end
  cached = {}
  markdown.prepare(cached, { bindings = {}, options = options }, 5,
    { { kind = 'assistant', lines = { 'intro', '', '> see [foo]' }, range = { 5, 0, 7, 11 } } }, 7)
  tail_spans = 0
  markdown.prepare(cached, { bindings = {}, options = options }, 5,
    { { kind = 'assistant', lines = { 'intro', '', '> see [foo]', '>', '> [foo]: /u' }, range = { 5, 0, 9, 11 } } }, 8)
  inline.parse = inline_parse
  check('added definition line parses the message once', tail_spans, 2, 3)
  cached = {}
  parsed(cached, { '[r]: /u', '', 'x *a', '| b* | c |', '|---|---|' })
  local resumed, full, reused = parsed(cached, { '[r]: /u', '', 'x *a', '| b* | c |', '|---|---|', '| 1 | 2 |' })
  check('resumed parse keeps elements', reused.kept, 1, 0)
  check('restart lines after a resumed parse', resumed.restarts, { 1, 3, 3, 3, 4, 4 }, { 1, 3, 3, 4, 4, 4 })
  check('restart lines after a full parse', full.restarts, { 1, 3, 3, 3, 4, 4 }, { 1, 3, 3, 4, 4, 4 })
  check('definitions before restart lines after a resumed parse', resumed.defined_before, { 0, 1, 1, 1, 1, 1 }, { 0, 1, 1, 0, 0, 0 })
  check('definitions before restart lines after a full parse', full.defined_before, { 0, 1, 1, 1, 1, 1 }, { 0, 1, 1, 0, 0, 0 })

  local function grown(label, bytes, shared)
    local state = {}
    parsed(state, { 'intro', '', 'a' })
    local _, _, grown_reused = parsed(state, { 'intro', '', ('a'):rep(bytes - #'intro\n\n') })
    check(label .. ' through a resumed parse', grown_reused.kept, 1, 0)
    local lower = { kind = 'assistant', lines = { 'x' }, range = { 1000, 0, 1000, 1 } }
    markdown.prepare(state, { bindings = {}, options = options }, 1000, { lower }, 1000)
    check(label .. ' counts in the shared cache', state.cache.bytes, shared, #'intro\n\na')
  end
  grown('message grown to the byte limit', 256 * 1024, 256 * 1024)
  grown('message grown past the byte limit', 256 * 1024 + 1, 0)

  local function over_limit(label, lines)
    reset(vim.list_extend(lines, { '%%[straps:assistant]%%', 'one *a*', '', 'two', '%%[straps:draft]%%', '*d*' }))
    local open_row = #lines - 3
    batch(function() append(open_row, { ' *b*' }) end)
    local before = ids(open_row - 2, open_row - 2)
    batch(function() append(open_row, { ' *c*' }) end)
    local after = ids(open_row - 2, open_row - 2)
    matches(label .. ' marks')
    batch(function() api.nvim_buf_set_lines(live, open_row - 2, open_row - 1, true, { 'one *a*' }) end)
    check(label .. ' keeps marks above the open paragraph', after, before, ids(open_row - 2, open_row - 2))
  end
  local plain = {}
  for i = 1, 2048 do plain[i] = '%%[straps:user]%% plain' end
  over_limit('edited message past the message limit', plain)
  over_limit('edited message past the byte limit', { '%%[straps:user]%%', ('a'):rep(256 * 1024) })

  local seed = 4
  local function random(n)
    seed = seed * 16807 % 2147483647
    return math.floor(seed / 2147483647 * n) + 1
  end
  local examples = vim.json.decode(table.concat(vim.fn.readfile(fixtures .. 'commonmark.json'), '\n'))
  local parts = {
    '[foo]: /url "title"\n', 'see [foo] and [bar][] and [baz][foo]\n', '[bar]: /other\n', '| a | b |\n|---|:-:|\n| **x** | `y` |\n',
    '| a | b |\n| **c** | d |\n', '\n| `e | f` | g |\n', '|---|\n', '- item:\n| a | b |\n', '\n|===|===|\n| x | y |\n',
    '- one\n- two\n\n  continued\n- [ ] task\n', '1. a\n2. b\n   - nested\n', '```lua\nlocal x = 1\n', '```\n', 'Title\n=====\n',
    'para\n---\n', '<div>\n*not emphasis*\n</div>\n', '<!-- comment\nstill\n-->\n', '> quote\nlazy\n> more\n',
    '    indented code\n\n    more\n', '## Heading with `code`\n',
    'Streamed **bold** `code` words and a [link](https://example.com), then more text.\n', '***\n',
    '~~~\ncode\n~~~\n', '- a\n\n[r]: /u\n\n- b [r]\n', 'www.example.com and https://example.com/a_b\n',
  }
  local steps, taken = 0, 0
  while steps < 400 do
    local chosen = {}
    for i = 1, random(7) + 2 do
      local part = examples[random(#examples)].markdown
      if random(2) == 1 then part, taken = parts[taken % #parts + 1], taken + 1 end
      chosen[i] = part .. (random(5) <= 3 and '\n' or '')
    end
    local text = table.concat(chosen):gsub('[%z\r]', ' ')
    local row, pos = open(random(2) == 1), 1
    while pos <= #text and steps < 400 do
      local size, roll = random(14), random(100)
      local chunk = vim.split(text:sub(pos, pos + size - 1), '\n', { plain = true })
      batch(function()
        local lines = api.nvim_buf_get_lines(live, 0, -1, true)
        if roll <= 6 and row > 4 then
          local edited = 2 + random(row - 2)
          api.nvim_buf_set_lines(live, edited, edited + 1, true, { lines[edited + 1] .. '*' })
        elseif roll <= 12 and row > 4 then
          local edited = 2 + random(row - 2)
          api.nvim_buf_set_lines(live, edited, edited + 1, true, { lines[edited + 1] })
        elseif roll <= 18 and row > 5 then
          local edited = 3 + random(row - 3)
          api.nvim_buf_set_lines(live, edited, edited + 1, true, {})
          row = row - 1
        end
        if roll > 94 then renderer.refresh(live) end
        if roll > 97 then
          renderer.set_enabled('markdown', false, live)
          renderer.set_enabled('markdown', true, live)
        end
        append(row, chunk)
      end)
      row, pos, steps = row + #chunk - 1, pos + size, steps + 1
      matches(('seeded step %d'):format(steps))
    end
  end
  api.nvim_buf_delete(live, { force = true })
  api.nvim_buf_delete(fresh, { force = true })
end
