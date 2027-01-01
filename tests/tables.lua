return function(check)
  local api = vim.api
  local renderer, registry = require('straps-render'), require('straps.registry')
  local ns = api.nvim_create_namespace('straps-render:markdown')
  local wraps = vim.fn.has('nvim-0.13') == 1
  local columns, outer, outer_buf = vim.o.columns, api.nvim_get_current_win(), api.nvim_get_current_buf()
  vim.o.columns = 40
  vim.cmd('tabnew')
  local buf, win = api.nvim_create_buf(false, true), api.nvim_get_current_win()
  api.nvim_win_set_buf(win, buf)
  vim.bo[buf].filetype = 'straps'
  vim.treesitter.start(buf, 'straps')
  vim.wo[win].conceallevel, vim.wo[win].concealcursor = 2, 'nc'

  local function shown(target)
    vim.cmd('redraw!')
    target = target or win
    local info, result = vim.fn.getwininfo(target)[1], {}
    for y = info.winrow, info.winrow + info.height - 1 do
      local cells = {}
      for x = info.wincol + info.textoff, info.wincol + info.width - 1 do cells[#cells + 1] = vim.fn.screenstring(y, x) end
      result[#result + 1] = (table.concat(cells):gsub('%s+$', ''))
    end
    while result[#result] == '' or result[#result] == '~' do table.remove(result) end
    return result
  end
  local function settle(ms)
    local settled = false
    vim.defer_fn(function() settled = true end, ms or 20)
    assert(vim.wait(1000, function() return settled end, 5), 'did not settle')
  end
  local function open(lines, draft)
    renderer.detach(buf)
    local text = draft and { '%%[straps:user]%%', 'q', '%%[straps:draft]%%' } or { '%%[straps:assistant]%%' }
    api.nvim_buf_set_lines(buf, 0, -1, false, vim.list_extend(text, lines))
    renderer.attach(buf)
    settle(60)
    api.nvim_win_set_cursor(win, { 1, 0 })
  end
  local function body(target) return vim.list_slice(shown(target), 2) end
  local function rows(label, actual, expected) check(label, actual, expected, {}) end
  local function marked()
    local result = {}
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
      mark[4].ns_id = nil
      result[#result + 1] = vim.inspect({ mark[2], mark[3], mark[4] }, { newline = '', indent = '' })
    end
    table.sort(result)
    return result
  end

  local function uses(option)
    return vim.iter(marked()):any(function(mark) return mark:find(option, 1, true) ~= nil end)
  end

  open({ '| name | n |', '| --- |:--:|', '| ab | 1 |' })
  rows('fitting table', body(), { '| name | n  |', '| ──── |:──:|', '| ab   | 1  |' })
  open({ '| a | b |', '|' .. ('-'):rep(40) .. '|---|', '| c | d |', '' })
  if wraps then rows('separator longer than the columns', body(), { '| a | b |', '| ─ | ─ |', '| c | d |' }) end

  local wide = { '| left | right |', '|---|--:|', '| one two three four five | six seven eight nine ten |', '| a | b |' }
  local wrapped = { '| left             |             right |', '| ──────────────── | ───────────────── |',
    '| one two three    |   six seven eight |',
    '| four five        |          nine ten |', '| a                |                 b |' }
  if not wraps then
    open(wide)
    check('wide table has no padding', uses('virt_text'), false, true)
    vim.cmd('tabclose')
    vim.o.columns = columns
    api.nvim_buf_delete(buf, { force = true })
    return
  end
  open(wide)
  rows('wrapped table', body(), wrapped)
  check('buffer text unchanged', api.nvim_buf_get_lines(buf, 1, -1, false), wide, {})
  vim.cmd('silent 2,5yank a')
  check('yank copies the source', vim.fn.getreg('a', 1, true), wide, {})

  open({ '| 界界界界界界界界界界界界 | supercalifragilisticexpialidocious |', '|:-:|---|', '| 界界界 | x |' })
  rows('double-width characters, a long word and centered cells', body(), {
    '| 界界界界界界界界 | supercalifragilis |', '|     界界界界     | ticexpialidocious |', '| ──────────────── | ───────────────── |',
    '|      界界界      | x                 |' })

  open({ '| k | v |', '|---|---|', '| a | start **bold `code` words that wrap** and [label](https://example.com/a/long/address) |' })
  rows('styled cell hides its source', body(), { '| k | v                                |', '| ─ | ──────────────────────────────── |',
    '| a | start bold code words that wrap  |', '|   | and label                        |' })
  open({ '| k | v |', '|---|---|', '| a | start here with **bold `code` words that wrap over** the end |' })
  local styled = {}
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, { 3, 0 }, { 3, -1 }, { details = true })) do
    local lines = mark[4].virt_lines or { mark[4].virt_text }
    for _, line in ipairs(lines) do
      for _, chunk in ipairs(line) do
        local groups = type(chunk[2]) == 'table' and chunk[2] or { chunk[2] }
        if vim.tbl_contains(groups, 'StrapsRenderBold') then styled[#styled + 1] = { chunk[1], #groups } end
      end
    end
  end
  table.sort(styled, function(a, b) return a[1] < b[1] end)
  check('style on both sides of a wrap', styled, { { ' words', 1 }, { 'bold ', 1 }, { 'code', 2 }, { 'that wrap over', 1 } }, {})

  local cells = '| one two three four five | six seven eight nine ten |'
  open({ '> | a | b |', '> |---|---|', '> ' .. cells })
  rows('table in a quote', body(), { '> | a               | b                |', '> | ─────────────── | ──────────────── |',
    '> | one two three   | six seven eight  |', '  | four five       | nine ten         |' })
  open({ '- | a | b |', '  |---|---|', '  ' .. cells })
  rows('table in a list item', body(), { '- | a               | b                |', '  | ─────────────── | ──────────────── |',
    '  | one two three   | six seven eight  |', '  | four five       | nine ten         |' })
  open({ 'a | b', '---|---', 'one two three four five | six seven eight nine ten' })
  rows('table with no outer pipes', body(), { ' a                 | b', ' ───────────────── | ──────────────────',
    ' one two three     | six seven eight', ' four five         | nine ten' })
  open({ '| a | b |', '|---|---|', cells .. ' extra |', '| short |' })
  check('extra cell stays visible', body()[3]:sub(-7), 'extra |', '')
  rows('short row', body()[#body()], '| short        |               |')
  renderer.detach(buf)
  api.nvim_buf_set_lines(buf, 0, -1, false, { '%%[straps:user]%% | a | b |', '|---|---|', cells })
  require('straps.ui').apply_render(buf)
  renderer.attach(buf)
  settle(60)
  rows('table on a marker line', vim.list_slice(shown(), 2), { '──────────── | a          | b          |', '| ────────── | ────────── |',
    '| one two    | six seven  |',
    '| three four | eight nine |', '| five       | ten        |' })
  require('straps.ui').detach_render(buf)
  open({ '| ' .. ('abcdef | '):rep(12), '|' .. ('---|'):rep(12), '| ' .. ('ghijkl | '):rep(12) })
  check('too many columns keeps the source', body()[1], ('| ' .. ('abcdef | '):rep(12)):sub(1, 40):gsub('%s+$', ''), '')

  vim.o.columns = 75
  open(wide)
  local function drawn_cells()
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
      if mark[4].virt_lines then
        return vim.fn.strdisplaywidth(vim.iter(mark[4].virt_lines[1]):map(function(chunk) return chunk[1] end):join(''))
      end
    end
  end
  local function widths() return vim.fn.strdisplaywidth(body()[2]) end
  vim.cmd('vsplit')
  local narrow = api.nvim_get_current_win()
  api.nvim_win_set_width(narrow, 30)
  settle()
  check('narrowest of two windows', widths(), 30, 40)
  check('same drawing in the narrow window', vim.fn.strdisplaywidth(body(narrow)[2]), 30, 40)
  api.nvim_win_set_width(narrow, 25)
  api.nvim_exec_autocmds('WinResized', {})
  settle()
  check('resize', widths(), 25, 30)
  api.nvim_win_set_buf(narrow, api.nvim_create_buf(false, true))
  settle()
  check('another buffer in the split', widths(), 49, 25)
  api.nvim_win_close(narrow, true)
  vim.o.columns = 40
  settle()
  rows('closed split', body(), wrapped)
  local float = api.nvim_open_win(buf, false, { relative = 'editor', row = 12, col = 2, width = 28, height = 8 })
  settle()
  check('floating window', widths(), 28, 40)
  api.nvim_win_close(float, true)
  settle()
  check('closed floating window', drawn_cells(), 40, 28)
  vim.wo[win].number = true
  settle()
  check('number column', widths(), 36, 40)
  api.nvim_buf_set_lines(buf, 0, 1, false, vim.list_extend(vim.split(('\n'):rep(1100), '\n'), { '%%[straps:assistant]%%' }))
  settle(90)
  check('number column with four digits', drawn_cells(), 35, 36)
  vim.wo[win].number = false
  open(wide)

  vim.wo[win].conceallevel = 0
  settle()
  check('no concealing keeps the source', body()[1], wide[1], '')
  vim.wo[win].conceallevel = 2
  settle()
  rows('concealing wraps again', body(), wrapped)
  api.nvim_win_set_cursor(win, { 4, 0 })
  vim.wo[win].concealcursor = ''
  settle()
  check('empty concealcursor shows the source under the cursor', body()[1], wide[1], '')
  api.nvim_win_set_cursor(win, { 1, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  rows('cursor outside the table', body(), wrapped)
  vim.wo[win].concealcursor = 'nc'

  open({ '| a | b |', '|---|---|' })
  for _, text in ipairs({ '| one two ', 'three four five ', '| six seven eight ', 'nine ten |\n| x | y |' }) do
    local last = api.nvim_buf_line_count(buf)
    if text:sub(1, 5) == '| one' then
      api.nvim_buf_set_lines(buf, last, last, false, { text })
    else
      api.nvim_buf_set_text(buf, last - 1, #api.nvim_buf_get_lines(buf, last - 1, last, false)[1], last - 1, -1, vim.split(text, '\n'))
    end
    settle(60)
  end
  local streamed = marked()
  check('streamed table wraps', vim.iter(streamed):any(function(mark) return mark:find('virt_lines', 1, true) ~= nil end), true, false)
  renderer.detach(buf)
  renderer.attach(buf)
  check('streamed table equals a new drawing', streamed, marked(), {})

  open(vim.list_extend({ 'first', 'second', 'third' }, wide))
  vim.wo[win].concealcursor = ''
  settle()
  local errors, notify_once = {}, vim.notify_once
  vim.notify_once = function(message) errors[#errors + 1] = message end
  api.nvim_win_set_cursor(win, { 8, 0 })
  api.nvim_buf_set_lines(buf, 1, 4, false, {})
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  settle(60)
  vim.notify_once = notify_once
  check('cursor movement right after an edit above the table', errors, {}, { '' })
  check('source under the cursor after that edit', body()[1], wide[1], '')
  vim.wo[win].concealcursor = 'nc'

  open({ wide[1] .. '\t', wide[2], wide[3] .. '\t', wide[4] })
  check('tab after the last pipe', vim.iter(body()):any(function(line) return line == '' end), false, true)
  open({ '| k | v |', '|---|---|', '| a | one &amp; two\tthree **bold** and more words that go on |' })
  local entity = {}
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, { 3, 0 }, { 3, -1 }, { details = true })) do
    for _, chunk in ipairs(mark[4].conceal == '' and mark[4].virt_text or {}) do entity[#entity + 1] = chunk[1] end
  end
  check('style after an entity and a tab', vim.tbl_contains(entity, 'bold') and vim.tbl_contains(entity, 'one & two three '), true, false)
  renderer.detach(buf)
  api.nvim_buf_set_lines(buf, 0, -1, false, { '%%[straps:user]%% | aaaaaaaaaa | bbbbbbbbbb |', '|---|---|', '| c | d |' })
  vim.o.columns = 60
  require('straps.ui').apply_render(buf)
  renderer.attach(buf)
  check('fitting table too wide for the space beside the label', vim.tbl_contains(shown(), '| c          | d          |'), true, false)
  require('straps.ui').detach_render(buf)
  vim.o.columns = 40

  open(wide)
  for name, case in pairs({ number = { true, 36 }, relativenumber = { true, 36 }, foldcolumn = { '2', 38 }, signcolumn = { 'yes', 38 } }) do
    local before = vim.wo[win][name]
    vim.wo[win][name] = case[1]
    settle()
    check('option ' .. name, widths(), case[2], 40)
    vim.wo[win][name] = before
    settle()
  end
  vim.wo[win].number = true
  settle()
  vim.wo[win].numberwidth = 8
  settle()
  check('option numberwidth', drawn_cells(), 32, 36)
  vim.wo[win].number, vim.wo[win].numberwidth = false, 4
  vim.wo[win].conceallevel = 1
  settle()
  check('conceallevel 1 keeps the source', body()[1], wide[1], '')
  vim.wo[win].conceallevel = 2
  settle()
  open({ wide[1], wide[2], wide[3], wide[4], '', 'x' })
  api.nvim_buf_set_lines(buf, -2, -1, false, { 'below' })
  api.nvim_win_call(win, function() vim.cmd('noautocmd setlocal foldcolumn=2') end)
  vim.uv.sleep(50)
  settle(1)
  check('width of a table above an edit', widths(), 38, 40)
  vim.wo[win].foldcolumn = '0'
  settle()
  open(wide)
  api.nvim_win_set_buf(win, outer_buf)
  settle()
  renderer.refresh(buf)
  check('hidden buffer keeps its width', uses('virt_lines'), true, false)
  api.nvim_win_set_buf(win, buf)
  vim.wo[win].conceallevel, vim.wo[win].concealcursor = 2, 'nc'

  registry.define({ name = 'fn.markdown_table', kind = 'fn', source = [[return function(element)
    local marks = require('straps-render.draw').table(element)
    element.rows = {}
    return marks
  end]] }, { scope = buf })
  local failures, original = {}, vim.notify
  vim.notify = function(message) failures[#failures + 1] = message end
  renderer.refresh(buf)
  vim.wo[win].concealcursor = ''
  api.nvim_win_set_cursor(win, { 4, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  vim.notify = original
  check('redefinition that changes its element gets a new one', failures, {}, { '' })
  check('redefinition that changes its element, under the cursor', body()[1], wide[1], '')
  vim.wo[win].concealcursor = 'nc'
  settle()
  rows('redefinition that changes its element, drawn again', body(), wrapped)
  registry.remove('fn.markdown_table', { scope = buf })
  renderer.refresh(buf)

  vim.o.ambiwidth = 'double'
  open({ '| name | n |', '| --- |:--:|', '| ab | 1 |' })
  rows('separator with double-width line characters', body(), { '| name | n  |', '| ---- |:--:|', '| ab   | 1  |' })
  vim.o.ambiwidth = 'single'
  renderer.detach(buf)
  api.nvim_buf_set_lines(buf, 0, -1, false, { '%%[straps:user]%% | a | b |', '|---|---|', cells })
  renderer.attach(buf)
  settle(60)
  local label_ns = api.nvim_create_namespace('tables-test-label')
  local function header_cells()
    return vim.iter(api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, { details = true })):fold(0, function(size, mark)
      for _, chunk in ipairs(mark[4].virt_text or {}) do size = size + vim.fn.strdisplaywidth(chunk[1]) end
      return size
    end)
  end
  local before_label = header_cells()
  api.nvim_buf_set_extmark(buf, label_ns, 0, 0, { virt_text = { { '12345' } }, virt_text_pos = 'inline' })
  vim.cmd('redraw')
  settle()
  check('label that grows after the drawing', header_cells(), before_label - 5, before_label)
  api.nvim_buf_clear_namespace(buf, label_ns, 0, -1)

  open(wide)
  local stock, notify, notices = marked(), vim.notify, {}
  vim.notify = function(message) notices[#notices + 1] = message end
  registry.define({ name = 'fn.markdown_table', kind = 'fn', source = [[return function(element)
    _G.straps_render_seen = { element.width, element.wrap }
    element.rows = {}
    error('boom')
  end]] }, { scope = buf })
  renderer.refresh(buf)
  vim.notify = notify
  check('failed redefinition of a wide table', marked(), stock, {})
  check('failed redefinition is reported', #notices, 1, 0)
  check('element fields', _G.straps_render_seen, { 40, true }, { 40 })
  _G.straps_render_seen = nil
  registry.remove('fn.markdown_table', { scope = buf })

  open({ '| name | size | place |', '|---|--:|:-:|', '| a | 1 | x |' })
  rows('fitting table with right and centered cells', body(), { '| name | size | place |', '|──────|─────:|:─────:|',
    '| a    |    1 |   x   |' })
  local narrow_table = { '| aaaaaa | bbbbbb | cccccc |', '|---|---|---|', '| a | b | c |' }
  vim.o.columns = 19
  open(narrow_table)
  check('columns of three cells', body()[2], '| aaa | bbb | ccc |', '')
  vim.o.columns = 18
  open(narrow_table)
  check('columns below three cells keep the source', body()[2], '| aaaaaa | bbbbbb', '')
  vim.o.columns = 40

  open(wide)
  vim.wo[win].concealcursor = ''
  api.nvim_win_set_cursor(win, { 4, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  check('source before the focus moves', drawn_cells(), nil, 40)
  vim.cmd('new')
  settle()
  check('focus in another window wraps the table', drawn_cells(), 40, nil)
  vim.cmd('close!')
  settle()
  check('focus back in the table shows the source', drawn_cells(), nil, 40)
  vim.cmd('split')
  vim.wo.concealcursor = ''
  api.nvim_win_set_cursor(0, { 1, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  check('cursor above the table in a second window', drawn_cells(), 40, nil)
  api.nvim_set_current_win(win)
  settle()
  check('focus in the first window of the same buffer', drawn_cells(), nil, 40)
  vim.cmd('only')
  settle()
  renderer.set_enabled('markdown', false, buf)
  for _, line in ipairs({ 1, 4, 1 }) do
    api.nvim_win_set_cursor(win, { line, 0 })
    api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  end
  check('cursor movement with the renderer off', marked(), {}, { '' })
  renderer.set_enabled('markdown', true, buf)
  local draw, reports = require('straps-render.draw'), {}
  local draw_table, once = draw.table, vim.notify_once
  vim.notify_once = function(message) reports[#reports + 1] = message end
  draw.table = function() draw.table = draw_table; error('intentional test failure') end
  api.nvim_win_set_cursor(win, { 4, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  vim.notify_once = once
  check('error while the cursor moves is reported', #reports, 1, 0)
  check('error while the cursor moves draws the buffer again', body()[1], wide[1], '')
  vim.wo[win].concealcursor = 'nc'

  vim.cmd('split')
  local both = api.nvim_get_current_win()
  vim.wo[both].concealcursor = 'nvc'
  vim.wo[win].concealcursor = 'nc'
  api.nvim_win_set_cursor(both, { 4, 0 })
  vim.cmd('normal! v')
  api.nvim_exec_autocmds('CursorMoved', { buffer = buf })
  check('selection with another window that shows its source', drawn_cells(), nil, 40)
  vim.cmd('normal! \27')
  api.nvim_win_close(both, true)
  settle()

  open(wide, true)
  check('wide table in the draft is not wrapped', uses('virt_text'), false, true)

  local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', 'NONE' }, { rpc = true })
  local function remote(source, ...) return vim.rpcrequest(child, 'nvim_exec_lua', source, { ... }) end
  remote([[
    local lines = ...
    vim.opt.rtp:prepend('straps')
    vim.opt.rtp:prepend('straps-render.nvim')
    vim.o.columns = 40
    require('straps-render').setup()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    vim.bo.filetype = 'straps'
    vim.treesitter.start(0, 'straps')
    vim.wo.conceallevel, vim.wo.concealcursor = 2, 'nc'
    require('straps-render').attach()
  ]], vim.list_extend(vim.list_extend({ '%%[straps:assistant]%%', 'above' }, wide), vim.list_extend({ '', 'between', '' }, wide)))
  local function wrapped_rows()
    return remote([[
      local found = {}
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace('straps-render:markdown'), 0, -1,
        { details = true })) do
        if mark[4].virt_lines then found[#found + 1] = mark[2] end
      end
      return found
    ]])
  end
  local function input(text, expected, label, wrong)
    vim.rpcrequest(child, 'nvim_input', text)
    vim.wait(1000, function() return vim.deep_equal(wrapped_rows(), expected) end, 10)
    check(label, wrapped_rows(), expected, wrong)
  end
  input('gg', { 4, 11 }, 'Normal mode wraps both tables', {})
  input('5G', { 4, 11 }, 'Normal mode wraps the table under the cursor', {})
  input('i', { 11 }, 'Insert mode shows the table under the cursor as source', { 4, 11 })
  input('<Esc>', { 4, 11 }, 'leaving Insert mode wraps the table again', { 11 })
  input('v', { 11 }, 'Visual mode shows the selected table as source', { 4, 11 })
  input('<Esc>2GV', { 4, 11 }, 'a selection above the tables changes nothing', {})
  input('8G', { 11 }, 'a selection over the first table with the cursor below it', { 4, 11 })
  input('G', {}, 'a selection over both tables', { 11 })
  input('<Esc>8G', { 4, 11 }, 'leaving Visual mode wraps both tables', {})
  input('5Gi<Down><Down><Down>', { 4, 11 }, 'moving out of the table in Insert mode', { 11 })
  input('<Up><Up><Up>x', { 11 }, 'typing in a table', { 4, 11 })
  input('<Esc>u', { 4, 11 }, 'undo in Normal mode', { 11 })
  for label, text in pairs({ Select = 'gh', ['blockwise Visual'] = '<C-v>', Replace = 'R' }) do
    input('5G0' .. text, { 11 }, label .. ' mode shows the table as source', { 4, 11 })
    input('<Esc>', { 4, 11 }, 'leaving ' .. label .. ' mode wraps the table again', { 11 })
  end
  input('GA<CR>x<Esc>8Gix<Up><Up>', { 11 }, 'entering a table right after an edit below it', { 4, 11 })
  input('<Down><Down>x<Esc>', { 4, 11 }, 'leaving a table right before an edit below it', { 11 })
  local function drawn_width(width)
    local function measured()
      return remote([[
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace('straps-render:markdown'), 0, -1,
          { details = true })) do
          if mark[4].virt_lines then
            return vim.fn.strdisplaywidth(vim.iter(mark[4].virt_lines[1]):map(function(chunk) return chunk[1] end):join(''))
          end
        end
      ]])
    end
    vim.wait(1000, function() return measured() == width end, 10)
    return measured()
  end
  vim.rpcrequest(child, 'nvim_input', ':set columns=90 | vsplit | vertical resize 30<CR>')
  check('resize command in a split', drawn_width(30), 30, 40)
  vim.rpcrequest(child, 'nvim_input', ':vertical resize 25<CR>')
  check('second resize command', drawn_width(25), 25, 30)
  vim.rpcrequest(child, 'nvim_input', ':only | set columns=50<CR>')
  check('screen resize', drawn_width(50), 50, 25)
  vim.rpcrequest(child, 'nvim_input', ':set signcolumn=yes:2<CR>')
  check('sign column', drawn_width(46), 46, 50)
  vim.rpcrequest(child, 'nvim_input', ':set signcolumn=auto<CR>')
  check('empty automatic sign column', drawn_width(50), 50, 46)
  remote([[vim.api.nvim_buf_set_extmark(0, vim.api.nvim_create_namespace('sign'), 1, 0, { sign_text = 'E' }); vim.cmd('redraw')]])
  check('sign placed in an automatic sign column', drawn_width(48), 48, 50)
  vim.rpcrequest(child, 'nvim_input', ':set signcolumn=no statuscolumn=abcdef<CR>')
  check('status column', drawn_width(44), 44, 50)
  vim.rpcrequest(child, 'nvim_input', ':set number statuscolumn=%=%l\\ <CR>')
  check('status column with line numbers', drawn_width(remote('return vim.fn.getwininfo(vim.api.nvim_get_current_win())[1].width') - 4), 46, 44)
  remote([[
    vim.cmd('set signcolumn=auto statuscolumn= nonumber')
    vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace('sign'), 0, -1)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { '%%[straps:user]%%', 'q', '%%[straps:assistant]%% | a | b |', '|---|---|', ..., '', 'tail' })
  ]], wide[3])
  check('before the substitute preview', drawn_width(27), 27, 25)
  vim.rpcrequest(child, 'nvim_input', ':%s/.*\\n/')
  for _, key in ipairs({ 'a', 'b', 'c', 'd' }) do
    settle(30)
    vim.rpcrequest(child, 'nvim_input', key)
  end
  settle(30)
  vim.rpcrequest(child, 'nvim_input', '<C-c>')
  remote([[vim.api.nvim_buf_set_extmark(0, vim.api.nvim_create_namespace('sign'), 1, 0, { sign_text = 'E' })]])
  check('sign after a substitute preview', drawn_width(25), 25, 27)
  check('messages after a substitute preview', remote([[return vim.fn.execute('messages'):find('Decoration provider', 1, true)]]), vim.NIL, 1)
  remote([[
    local wiped = vim.api.nvim_get_current_buf()
    vim.cmd('silent! only | messages clear | enew! | noautocmd bwipeout! ' .. wiped)
    for _ = 1, 4 do vim.cmd('redraw!') end
  ]])
  settle(60)
  check('buffer wiped without autocommands', remote([[return vim.fn.execute('messages')]]), '', 'error')
  vim.fn.jobstop(child)

  api.nvim_set_current_win(win)
  vim.cmd('tabclose')
  vim.o.columns = columns
  api.nvim_set_current_win(outer)
  api.nvim_buf_delete(buf, { force = true })
end
