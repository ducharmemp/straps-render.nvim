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

  local function marks()
    return api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  end
  local function prefix()
    local ids = {}
    for _, m in ipairs(marks()) do
      if m[2] == 1 then ids[#ids + 1] = m[1] end
    end
    table.sort(ids)
    return ids
  end
  local function normalized()
    local result = {}
    for _, m in ipairs(marks()) do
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
    renderer.refresh(buf)
    check(label .. ' prefix IDs', preserved, ids, prefix())
    check(label .. ' full refresh', actual, normalized(), {})
  end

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
  check('split removes fence span', has(8, 'Code'), false, true)
  timed('delete marker', function() replace(9, 10, {}) end)
  check('merged fence', has(8, 'Code'), true, false)
  api.nvim_buf_call(buf, function() vim.cmd('let &l:undolevels = &l:undolevels') end)
  timed('delete closing fence', function() replace(10, 11, {}) end)
  check('open fence removes code', has(8, 'Code'), false, true)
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
  api.nvim_buf_delete(buf, { force = true })
end
