return function(check)
  local api = vim.api
  local renderer, registry, sections = require('straps-render'), require('straps.registry'), require('straps-render.sections')
  local ns = api.nvim_create_namespace('straps-render:markdown')
  local buf, outer = api.nvim_create_buf(false, true), api.nvim_get_current_buf()
  local lines = {
    '%%[straps:user]%%', '# Before', 'own 1', '**owned**', '```lua', 'local x', '```', 'end 1', '**after**',
    '%%[straps:assistant]%%', '**reply**', '%%[straps:user]%%', 'own 2', '**owned**', 'end 2', '%%[straps:draft]%%', '*draft*',
  }
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = 'straps'
  vim.treesitter.start(buf, 'straps')
  renderer.attach(buf)
  api.nvim_set_current_buf(buf)

  local function rows()
    local found, result = {}, {}
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})) do found[mark[2]] = true end
    for row in pairs(found) do result[#result + 1] = row end
    table.sort(result)
    return result
  end
  local function settle()
    local settled = false
    vim.defer_fn(function() settled = true end, 90)
    assert(vim.wait(1000, function() return settled end, 5), 'did not settle')
  end
  local function replace(first, last, text) api.nvim_buf_set_lines(buf, first, last, true, text) end
  local function find(block)
    local first
    for i, line in ipairs(block.lines) do
      if line:find('^own') then first = block.range[1] + i - 1 end
      if first and line:find('^end') then return first, block.range[1] + i - 1 end
    end
  end
  local calls, kinds, problems, notify_once = {}, {}, {}, vim.notify_once
  local function last() return calls[#calls] end
  local function drawn(target, ranges)
    if target == buf then calls[#calls + 1] = ranges end
  end
  vim.notify_once = function(message) problems[#problems + 1] = message end

  local plain = rows()
  check('all rows without a section', plain, { 1, 3, 4, 5, 8, 10, 13, 16 }, {})
  renderer.add_section('test', { find = function(block) kinds[block.kind] = true; return find(block) end, drawn = drawn })
  check('added to an attached buffer', last(), { { 2, 7 }, { 12, 14 } }, {})
  check('owned rows have no Markdown', rows(), { 1, 8, 10, 16 }, plain)
  check('find gets prose blocks', kinds, { user = true, assistant = true, draft = true }, { user = true })
  check('buffer text unchanged', api.nvim_buf_get_lines(buf, 0, -1, false), lines, {})

  local count = #calls
  renderer.register('section-neighbor', { render = function() end })
  renderer.refresh(buf, 'section-neighbor')
  check('refresh of another renderer', #calls, count, count + 1)

  replace(16, 17, { '**typed**' })
  settle()
  check('ranges after an edit below', last(), { { 2, 7 }, { 12, 14 } }, { { 12, 14 } })
  replace(10, 10, { 'inserted' })
  settle()
  check('ranges after a line above the second', last(), { { 2, 7 }, { 13, 15 } }, { { 2, 7 }, { 12, 14 } })
  check('rows after a line above the second', rows(), { 1, 8, 11, 17 }, {})
  replace(3, 4, { '*edited*', '*twice*' })
  settle()
  check('ranges after an edit inside', last(), { { 2, 8 }, { 14, 16 } }, { { 2, 7 }, { 13, 15 } })
  local incremental = rows()
  renderer.detach(buf)
  check('detached', last(), {}, { {} })
  renderer.attach(buf)
  check('new drawing equals the incremental one', rows(), incremental, {})
  check('attached again', last(), { { 2, 8 }, { 14, 16 } }, {})
  replace(7, 9, { '```', 'done' })
  settle()
  check('range edited away', last(), { { 14, 16 } }, { { 2, 8 }, { 14, 16 } })
  check('Markdown draws the released rows', vim.tbl_contains(rows(), 4), true, false)
  replace(8, 9, { 'end 1' })
  settle()
  check('range restored', last(), { { 2, 8 }, { 14, 16 } }, { { 14, 16 } })
  check('owned rows are cleared again', rows(), incremental, {})
  renderer.add_section('growing', { find = function(block)
    if block.lines[1] ~= '*top*' then return end
    return block.range[1] + (block.lines[7] == 'all' and 0 or 2), block.range[1] + 3
  end, drawn = function() end })
  local blocks_seen = {}
  renderer.add_section('inline', { find = function(block)
    blocks_seen[#blocks_seen + 1] = { block.kind, #block.lines, (block.attrs or {}).phase }
    if block.lines[1] == '*inline*' then return block.range[1] + 1, block.range[1] + 1 end
  end, drawn = function() end })
  local saved = api.nvim_buf_get_lines(buf, 0, -1, true)
  replace(0, -1, { '%%[straps:user]%%', '*top*', '*one*', '*two*', '*three*', '*four*', '', 'some', '*end*', '%%[straps:draft]%%', '' })
  settle()
  check('rows before the range grows', rows(), { 1, 2, 5, 8 }, { 5, 8 })
  replace(7, 8, { 'all' })
  settle()
  check('rows after an edit below the range grows it', vim.tbl_contains(rows(), 1), false, true)
  blocks_seen = {}
  replace(0, -1, { '%%[straps:assistant_commentary]%% *inline*', '*owned*', '*below*', '%%[straps:tool_result]%% {}', '*tool*',
    '%%[straps:draft]%%', '' })
  settle()
  check('find gets a message with text on its marker line as one block', blocks_seen[1], { 'assistant', 3, 'commentary' }, { 'assistant',
    1, 'commentary' })
  check('find gets no tool result', vim.iter(blocks_seen):any(function(seen) return seen[1] == 'tool_result' end), false, true)
  local on_marker = api.nvim_buf_get_extmarks(buf, ns, { 0, 0 }, { 0, -1 }, {})[1]
  check('text on the marker line before owned rows', { rows(), on_marker[3] }, { { 0, 2 }, #'%%[straps:assistant_commentary]%% ' }, { { 0,
    2 }, 0 })
  replace(0, -1, saved)
  settle()
  check('no problem reported', problems, {}, { '' })

  local function selected(row, keys)
    api.nvim_win_set_cursor(0, { row, 0 })
    vim.fn.setreg('a', 'nothing')
    pcall(vim.cmd, 'silent normal "ay' .. keys)
    return vim.fn.getreg('a')
  end
  check('owned code is not a text object', selected(7, 'aC'), 'nothing', '')
  renderer.set_enabled('markdown', false, buf)
  check('turned off', last(), {}, { {} })
  check('code is a text object when the renderer is off', selected(7, 'aC'), '```lua\nlocal x\n```\n', 'nothing')
  renderer.set_enabled('markdown', true, buf)
  check('turned on', last(), { { 2, 8 }, { 14, 16 } }, {})

  registry.define({ name = 'fn.markdown_heading', kind = 'fn', source = 'return function() return {} end' }, { scope = buf })
  renderer.refresh(buf)
  check('sections with a redefined entry', last(), { { 2, 8 }, { 14, 16 } }, {})
  check('rows with a redefined entry', rows(), { 9, 12, 18 }, incremental)
  registry.remove('fn.markdown_heading', { scope = buf })

  local draw = require('straps-render.draw')
  local text = draw.text
  draw.text = function() error('intentional test failure') end
  renderer.refresh(buf)
  draw.text = text
  check('failed pass', last(), {}, { {} })
  renderer.refresh(buf)
  check('pass after a failed one', last(), { { 2, 8 }, { 14, 16 } }, {})

  problems = {}
  local broken, attempts, replaced = true, {}, #calls
  renderer.add_section('test', { find = find, drawn = function(target, ranges)
    if target ~= buf then return end
    attempts[#attempts + 1] = ranges
    if broken and #ranges > 0 then error('intentional test failure') end
  end })
  check('replaced section gets no ranges', { #calls, last() }, { replaced + 1, {} }, { replaced, {} })
  check('failing section', attempts, { { { 2, 8 }, { 14, 16 } }, {} }, {})
  local all = rows()
  check('Markdown draws the rows of a failing section', vim.tbl_contains(all, 4) and vim.tbl_contains(all, 15), true, false)
  check('failure reported', #problems, 1, 0)
  check('failure names the section', problems[1]:find('section test', 1, true) ~= nil, true, false)
  replace(17, 18, { '*more*' })
  replace(17, 18, { '%%[straps:draft]%%' })
  settle()
  check('failed section stays off', attempts[#attempts], {}, { {} })
  broken = false
  api.nvim_buf_call(buf, function() vim.cmd('StrapsRenderRefresh') end)
  check('refresh command tries again', attempts[#attempts], { { 2, 8 }, { 14, 16 } }, {})
  check('recovered rows', rows(), incremental, all)

  for label, result in pairs({ ['outside the block'] = { 0, 3 }, reversed = { 4, 3 }, missing = { 2 }, ['below the block'] = { 2, 10 },
    fraction = { 2, 3.5 } }) do
    problems = {}
    renderer.add_section('test', { find = function() return unpack(result) end, drawn = drawn })
    check('invalid range ' .. label, { last(), rows() }, { {}, all }, { {}, incremental })
    check('invalid range reported ' .. label, #problems > 0, true, false)
  end
  for name, action in pairs({ refresh = function() renderer.refresh(buf) end, detach = function() renderer.detach(buf) end,
    attach = function() renderer.attach(buf) end, add_section = function() renderer.add_section('nested', {}) end,
    set_enabled = function() renderer.set_enabled('markdown', false, buf) end, setup = function() renderer.setup() end,
    register = function() renderer.register('nested', {}) end }) do
    problems = {}
    renderer.add_section('test', { find = function(block) action(); return find(block) end, drawn = drawn })
    check(name .. ' inside find', { last(), rows() }, { {}, all }, { {}, incremental })
    check(name .. ' inside find is reported', problems[1]:find('vim.schedule', 1, true) ~= nil, true, false)
    problems = {}
    renderer.add_section('test', { find = find, drawn = function() action() end })
    check(name .. ' inside drawn', rows(), all, incremental)
    check(name .. ' inside drawn is reported', problems[1]:find('vim.schedule', 1, true) ~= nil, true, false)
  end
  renderer.add_section('test', { find = find, drawn = drawn })
  check('new section after an error in drawn', rows(), incremental, all)

  renderer.add_section('test', { find = function() error('intentional test failure') end, drawn = drawn })
  check('error in find', { last(), rows() }, { {}, all }, { {}, incremental })

  renderer.add_section('test', { find = find, drawn = drawn })
  local second
  renderer.add_section('second', { find = find, drawn = function(target, ranges) if target == buf then second = ranges end end })
  check('first section owns a block', { last(), second }, { { { 2, 8 }, { 14, 16 } }, {} }, { {}, last() })
  sections.configure({ test = false })
  renderer.refresh(buf)
  check('section turned off by its option', second, { { 2, 8 }, { 14, 16 } }, {})
  sections.configure({ test = false, second = false })
  renderer.refresh(buf)
  check('all sections turned off', rows(), all, incremental)
  sections.configure()
  check('invalid section', pcall(renderer.add_section, 'bad', { find = find }), false, true)

  local doomed = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(doomed, 0, -1, false, { '%%[straps:user]%%', 'own', 'end' })
  vim.bo[doomed].filetype = 'straps'
  vim.treesitter.start(doomed, 'straps')
  local deleted = false
  renderer.add_section('deleting', { find = function() end, drawn = function(target)
    if target ~= doomed or deleted then return end
    deleted = true
    api.nvim_buf_delete(doomed, { force = true })
  end })
  check('section that deletes the buffer', pcall(renderer.attach, doomed), true, false)
  check('deleted buffer', api.nvim_buf_is_valid(doomed), false, true)
  renderer.add_section('deleting', { find = function() end, drawn = function() end })
  local opened = api.nvim_create_buf(false, true)
  local waiting = false
  renderer.add_section('waiting', { find = function() end, drawn = function(target)
    if target ~= buf or waiting then return end
    waiting = true
    api.nvim_buf_set_lines(opened, 0, -1, false, { '%%[straps:user]%%', '**text**' })
    vim.treesitter.start(opened, 'straps')
    vim.bo[opened].filetype = 'straps'
    vim.wait(30)
  end })
  check('session opened while a section waits', #api.nvim_buf_get_extmarks(opened, ns, 0, -1, {}) > 0, true, false)
  renderer.add_section('waiting', { find = function(block)
    if block.lines[1] == '**text**' then vim.bo[opened].filetype = 'text' end
  end, drawn = function() end })
  check('filetype changed in find', #api.nvim_buf_get_extmarks(opened, ns, 0, -1, {}), 0, 1)
  renderer.add_section('waiting', { find = function() end, drawn = function() end })
  api.nvim_buf_delete(opened, { force = true })

  count = #calls
  api.nvim_set_current_buf(outer)
  api.nvim_buf_delete(buf, { force = true })
  check('unloaded', { #calls, last() }, { count + 1, {} }, { count, {} })
  for _, name in ipairs({ 'test', 'second' }) do renderer.add_section(name, { find = function() end, drawn = function() end }) end
  vim.notify_once = notify_once

  local fresh = vim.fn.system({ vim.v.progpath, '--headless', '-u', 'NONE', '--cmd', 'set rtp^=straps,straps-render.nvim', '-c', [[lua
    local seen
    local r = require('straps-render')
    r.add_section('early', { find = function(block) return block.range[1], block.range[3] end, drawn = function(_,
      ranges) seen = ranges end })
    r.setup({ renderers = { markdown = { sections = { other = false } } } })
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { '%%[straps:user]%%', 'text' })
    vim.bo.filetype = 'straps'
    vim.treesitter.start(0, 'straps')
    r.attach()
    io.write(vim.inspect(seen, { newline = '', indent = '' }))
    r.setup({ renderers = { markdown = { sections = { early = false } } } })
    seen = 'not called'
    vim.wait(50)
    r.refresh()
    io.write(' ' .. tostring(seen))
  ]], '-c', 'qa!' })
  check('added before setup, then turned off in setup', fresh, '{ { 1, 1 } } not called', '')
end
