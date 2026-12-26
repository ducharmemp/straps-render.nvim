vim.opt.rtp:prepend('straps')
vim.opt.rtp:prepend('straps-render.nvim')
local api = vim.api
local renderer = require('straps-render')
local buf = api.nvim_get_current_buf()
local function check(label, actual, expected, wrong)
  local function compare(value) assert(vim.deep_equal(value, expected), label .. ': ' .. vim.inspect(value)) end
  compare(actual)
  assert(not pcall(compare, wrong), 'weak check: ' .. label)
end
local function marks(name)
  return api.nvim_buf_get_extmarks(buf, api.nvim_create_namespace('straps-render:' .. name), 0, -1, { details = true })
end
local function styles(row)
  local groups = {}
  for _, m in ipairs(marks('markdown')) do
    if m[2] == row and m[4].hl_group then table.insert(groups, m[4].hl_group) end
  end
  return groups
end
local lines = {
  '%%[straps:assistant]%% **inline**', '*unfinished', '%%[straps:tool_result]%% {"is_error":true}', '~~error~~',
  '%%[straps:user]%%', 'end* src/*/bar lib/*/baz ~approx~', '| **a** | x |', '|---|---|', '| 界界 | `hello` |',
  '```lua', 'local x = "*text*"', '```', '%%[straps:draft]%%', '*draft*',
}
api.nvim_buf_set_lines(buf, 0, -1, false, lines)
check('before setup', renderer.ready(), false, true)
renderer.setup()
local described = {}
for name, command in pairs(api.nvim_get_commands({})) do
  if vim.startswith(name, 'StrapsRender') then described[name] = vim.startswith(command.definition, 'straps-render: ') end
end
check('command descriptions', described, { StrapsRenderEnable = true, StrapsRenderDisable = true, StrapsRenderRefresh = true }, {})
check('after setup', renderer.ready(), true, false)
vim.bo.filetype = 'straps'
vim.treesitter.start(buf, 'straps')
local p = vim.treesitter.get_parser(buf)
p:parse(true)
check('before', p:children().markdown ~= nil, true, false)
renderer.attach()
check('gated', p:children().markdown == nil, true, false)
check('marker offset', styles(0), { 'StrapsRenderBold' }, {})
check('marker byte', marks('markdown')[2][3], #'%%[straps:assistant]%% **', 2)
check('unterminated', styles(1), {}, { 'StrapsRenderItalic' })
check('tools', styles(3), {}, { 'StrapsRenderStrike' })
check('paths', styles(5), {}, { 'StrapsRenderItalic' })
check('draft', styles(13), { 'StrapsRenderItalic' }, {})
check('lua', vim.tbl_contains(styles(10), function(group) return group:match('^@.+%.lua$') ~= nil end, { predicate = true }), true, false)
check('fence isolation', vim.tbl_contains(styles(10), 'StrapsRenderItalic'), false, true)
vim.wo.conceallevel = 2
vim.wo.concealcursor = 'nc'
local function columns(row)
  api.nvim_win_set_cursor(0, { row, 0 })
  vim.cmd('redraw!')
  local result = {}
  local y = vim.fn.screenpos(0, row, 1).row
  for x = 1, 35 do if vim.fn.screenstring(y, x) == '|' then table.insert(result, x) end end
  return result
end
check('header', columns(7), { 1, 8, 16 }, { 1, 7, 16 })
check('separator', columns(8), { 1, 8, 16 }, { 1, 5, 9 })
vim.cmd('split')
check('wide cell', columns(9), { 1, 8, 16 }, { 1, 7, 15 })
vim.cmd('close')
dofile('straps-render.nvim/tests/incremental.lua')(check)
dofile('straps-render.nvim/tests/redefine.lua')(check)
dofile('straps-render.nvim/tests/textobjects.lua')(check)
renderer.register('errors', {
  matches = function(block) return block.kind == 'tool_result' and block.attrs.is_error end,
  render = function(block, ctx) ctx:highlight(block.range, 'DiagnosticError') end,
})
check('tool row', marks('errors')[1][2], 3, 2)
renderer.set_enabled('errors', false)
check('cleanup', #marks('errors'), 0, 1)
check('independent', styles(0), { 'StrapsRenderBold' }, {})
check('unchanged', api.nvim_buf_get_lines(buf, 0, -1, false), lines, {})
api.nvim_buf_set_lines(buf, 12, 13, false, {})
renderer.refresh()
check('deleted draft marker', styles(12), { 'StrapsRenderItalic' }, {})
check('restored draft marker', vim.wait(500, function()
  return api.nvim_buf_get_lines(buf, 12, 13, false)[1] == '%%[straps:draft]%%'
end), true, false)
api.nvim_buf_set_lines(buf, 13, 14, false, { '~~done~~' })
check('stream', vim.wait(500, function() return styles(13)[1] == 'StrapsRenderStrike' end), true, false)
api.nvim_buf_set_lines(buf, 13, 14, false, { '**read/write**' })
renderer.refresh()
check('slash', styles(13), { 'StrapsRenderBold' }, {})
local hidden = {}
for _, m in ipairs(marks('markdown')) do
  if m[2] == 13 and m[4].conceal == '' then table.insert(hidden, { m[3], m[4].end_col }) end
end
check('delimiters', hidden, { { 0, 2 }, { 12, 14 } }, {})
api.nvim_buf_set_lines(buf, 13, 14, false, { '__foo_bar__' })
renderer.refresh()
check('identifier', styles(13), { 'StrapsRenderBold' }, {})
api.nvim_buf_set_lines(buf, 13, 14, false, { '**/tmp** ~~/tmp~~' })
renderer.refresh()
check('absolute paths', styles(13), { 'StrapsRenderBold', 'StrapsRenderStrike' }, {})
api.nvim_buf_set_lines(buf, 13, 14, false, { '**restart**' })
vim.cmd('StrapsRenderDisable')
check('restored', p:children().markdown ~= nil, true, false)
check('detached', #marks('markdown'), 0, 1)
vim.cmd('StrapsRenderEnable')
check('reattached', p:children().markdown == nil, true, false)
vim.treesitter.stop(buf)
renderer.refresh()
check('no highlighter', #marks('markdown'), 0, 1)
vim.treesitter.start(buf, 'lua')
renderer.refresh()
check('wrong highlighter', #marks('markdown'), 0, 1)
vim.treesitter.stop(buf)
vim.treesitter.start(buf, 'straps')
renderer.refresh()
check('restart', styles(13), { 'StrapsRenderBold' }, {})
dofile('straps-render.nvim/tests/decorations.lua')(buf, renderer, check)
vim.bo.filetype = 'text'
check('filetype', #marks('markdown'), 0, 1)
local custom = dofile('straps-render.nvim/lua/straps-render/init.lua')
local visited = {}
custom.register('markdown', { render = function(block) visited[#visited + 1] = block.lines[1] end })
custom.setup()
local scratch = api.nvim_create_buf(false, true)
api.nvim_buf_set_lines(scratch, 0, -1, false, { '%%[straps:user]%%', 'history', '%%[straps:assistant]%%', 'tail' })
vim.bo[scratch].filetype = 'straps'
custom.attach(scratch)
visited = {}
api.nvim_buf_set_lines(scratch, 3, 4, false, { 'edited' })
check('custom timer', vim.wait(500, function() return #visited > 0 end), true, false)
check('custom markdown full pass', visited, { 'history', 'edited' }, { 'edited' })
api.nvim_buf_delete(scratch, { force = true })
print('straps-render tests passed')
