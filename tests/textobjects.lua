return function(check)
  local api = vim.api
  local renderer = require('straps-render')
  local home = api.nvim_get_current_buf()
  local report = vim.o.report
  vim.o.report = 9999
  local lines = {
    '%%[straps:assistant]%%', 'before', '```lua', 'local a', 'local b', '```', 'between', '```', '```',
    '%%[straps:tool_result]%% {}', '```', 'tool', '```', '%%[straps:draft]%%', '~~~', 'draft', '~~~', 'after',
  }
  local function open(before)
    local buf = api.nvim_create_buf(false, true)
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    api.nvim_set_current_buf(buf)
    if before then before(buf) end
    vim.bo[buf].filetype = 'straps'
    vim.treesitter.start(buf, 'straps')
    renderer.attach(buf)
    return buf
  end
  local buf = open()
  local function text() return api.nvim_buf_get_lines(buf, 0, -1, false) end
  local function press(row, keys, col)
    vim.cmd('normal! \27')
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.fn.setreg('"', 'keep')
    api.nvim_win_set_cursor(0, { row, col or 0 })
    api.nvim_feedkeys(vim.keycode(keys), 'mx', false)
    return vim.fn.getreg('"')
  end
  local function without(first, last)
    local result = vim.deepcopy(lines)
    for _ = first, last do table.remove(result, first) end
    return result
  end

  local original = lines
  lines = { '%%[straps:assistant]%% ```', 'body', '```', '```', 'second', '```', '%%[straps:draft]%%', '' }
  for _, keys in ipairs({ 'daC', 'diC' }) do
    for row = 1, 3 do
      check(keys .. ' marker register ' .. row, press(row, keys), 'keep', 'body\n')
      check(keys .. ' marker source ' .. row, text(), lines, without(1, 3))
    end
  end
  check('later standalone block', press(5, 'yiC'), 'second\n', 'keep')
  lines = { '%%[straps:assistant]%%', '    code', '', '```', 'body', '%%[straps:user]%%', 'next' }
  for _, keys in ipairs({ 'daC', 'diC' }) do
    for _, row in ipairs({ 2, 4, 5 }) do
      check(keys .. ' nonselectable register ' .. row, press(row, keys), 'keep', 'body\n')
      check(keys .. ' nonselectable source ' .. row, text(), lines, without(4, 5))
    end
  end
  lines = original
  for _, selection in ipairs({ 'inclusive', 'exclusive' }) do
    vim.o.selection = selection
    for _, row in ipairs({ 3, 4, 6 }) do
      check(selection .. ' body from ' .. row, press(row, 'yiC'), 'local a\nlocal b\n', 'local a\n')
      check(selection .. ' block from ' .. row, press(row, 'yaC'), '```lua\nlocal a\nlocal b\n```\n', 'local a\nlocal b\n')
    end
  end
  vim.o.selection = 'inclusive'
  for _, mode in ipairs({ 'v', 'V', '<C-v>' }) do
    check('body from ' .. mode, press(4, mode .. 'iCy', 3), 'local a\nlocal b\n', 'keep')
    check('block from ' .. mode, press(4, mode .. 'aCy', 3), '```lua\nlocal a\nlocal b\n```\n', 'keep')
    local plain = press(2, mode .. 'ly')
    press(2, mode .. 'liC')
    api.nvim_feedkeys('y', 'mx', false)
    check('miss keeps ' .. mode .. ' selection', vim.fn.getreg('"'), plain, 'keep')
  end
  check('draft', press(16, 'yiC'), 'draft\n', 'keep')
  press(4, 'diC')
  check('delete body', text(), without(4, 5), lines)
  press(4, 'daC')
  check('delete block', text(), without(3, 6), lines)

  for label, target in pairs({ ['empty body'] = { 8, 'iC' }, ['outside'] = { 2, 'iC' }, ['outside block'] = { 7, 'aC' },
    ['tool result'] = { 12, 'iC' }, ['marker'] = { 1, 'aC' } }) do
    for keys, visible in pairs({ y = '', d = '', c = 'X<Esc>', ['>'] = '' }) do
      check(label .. ' ' .. keys .. ' register', press(target[1], keys .. target[2] .. visible), 'keep', '')
      if keys ~= 'c' then check(label .. ' ' .. keys .. ' text', text(), lines, {}) end
    end
    check(label .. ' ends the operator', press(target[1], 'y' .. target[2] .. 'j'), 'keep', '')
    press(target[1], 'c' .. target[2])
    check(label .. ' c text', text(), lines, {})
    check(label .. ' c mode', api.nvim_get_mode().mode, 'n', 'i')
  end
  for _, keys in ipairs({ 'diCjx', 'yiCP', 'viCd' }) do
    vim.fn.setreg('q', keys)
    press(2, '@q')
    check('miss stops macro ' .. keys, text(), lines, {})
  end
  check('empty block', press(8, 'yaC'), '```\n```\n', 'keep')
  press(4, 'diC')
  api.nvim_win_set_cursor(0, { 14, 0 })
  api.nvim_feedkeys('.', 'mx', false)
  check('repeat finds the block under the cursor', text()[14], '~~~', 'draft')

  local function owned(target_buf)
    local result = {}
    for _, mode in ipairs({ 'o', 'x' }) do
      for _, map in ipairs(api.nvim_buf_get_keymap(target_buf, mode)) do
        if map.lhs == 'iC' or map.lhs == 'aC' then result[#result + 1] = mode .. map.lhs .. (map.rhs or '') end
      end
    end
    table.sort(result)
    return result
  end
  local all = { 'oaC', 'oiC', 'xaC', 'xiC' }
  check('mapped', owned(buf), all, {})
  vim.cmd('StrapsRenderEnable')
  vim.cmd('StrapsRenderDisable')
  check('disabled after two enables', owned(buf), {}, all)
  vim.cmd('StrapsRenderEnable')
  check('enabled', owned(buf), all, {})
  vim.keymap.set('o', 'iC', 'ip', { buffer = buf })
  vim.cmd('StrapsRenderDisable')
  check('replacement kept', owned(buf), { 'oiCip' }, {})
  api.nvim_buf_delete(buf, { force = true })

  buf = open(function(b) vim.keymap.set('x', 'aC', 'ap', { buffer = b }) end)
  check('earlier map kept', owned(buf), { 'oaC', 'oiC', 'xaCap', 'xiC' }, all)
  vim.cmd('StrapsRenderDisable')
  check('earlier map survives', owned(buf), { 'xaCap' }, {})
  vim.cmd('StrapsRenderEnable')
  renderer.setup({ renderers = { markdown = { code_blocks = false, tables = false } } })
  local function count(row)
    local ns = api.nvim_create_namespace('straps-render:markdown')
    return #api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, {})
  end
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  renderer.refresh(buf)
  check('no code drawing', count(2), 0, 1)
  check('works without code drawing', press(4, 'yiC'), 'local a\nlocal b\n', 'keep')
  renderer.setup({ renderers = { markdown = { textobjects = false } } })
  check('option off', owned(buf), { 'xaCap' }, all)
  renderer.setup({ renderers = { markdown = { enabled = false } } })
  check('renderer off', owned(buf), { 'xaCap' }, all)
  renderer.setup()
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  renderer.refresh(buf)
  check('code drawing', count(2) > 0, true, false)
  vim.o.report = report
  api.nvim_set_current_buf(home)
  api.nvim_buf_delete(buf, { force = true })
end
