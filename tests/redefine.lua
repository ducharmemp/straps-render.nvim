return function(check)
  local api = vim.api
  local renderer = require('straps-render')
  local registry = require('straps.registry')
  local buf = api.nvim_create_buf(false, true)
  local ns = api.nvim_create_namespace('straps-render:markdown')
  local lines = {
    '%%[straps:assistant]%%', '# Title', '| **a** | b |', '|---|---|', '| c | dd |', '```lua', 'local x = 1', '```',
    '%%[straps:draft]%%', '# **Draft**', 'text',
  }
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = 'straps'
  vim.treesitter.start(buf, 'straps')
  renderer.attach(buf)

  local function drawn()
    local result = {}
    for _, m in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
      m[4].ns_id = nil
      result[#result + 1] = vim.inspect({ m[2], m[3], m[4] }, { newline = '', indent = '' })
    end
    table.sort(result)
    return result
  end
  local function groups(row)
    local result = {}
    for _, m in ipairs(api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, { details = true })) do
      if m[4].hl_group then result[#result + 1] = m[4].hl_group end
    end
    return result
  end
  local function edit(text)
    api.nvim_buf_set_lines(buf, 10, 11, false, { text })
    local settled = false
    vim.defer_fn(function() settled = true end, 90)
    assert(vim.wait(1000, function() return settled end, 5), 'edit did not settle')
  end
  local function define(kind, source, scope)
    registry.define({ name = 'fn.markdown_' .. kind, kind = 'fn', source = source }, { scope = scope or buf })
  end
  local function restore(kind)
    registry.remove('fn.markdown_' .. kind, { scope = buf })
    renderer.refresh(buf)
  end
  local notices, levels, notify = {}, {}, vim.notify
  vim.notify = function(message, level) notices[#notices + 1], levels[#levels + 1] = message, level end
  local function fails(label, kind, source, reason)
    local before = drawn()
    notices, levels = {}, {}
    define(kind, source)
    renderer.refresh(buf)
    check(label .. ' default drawing', drawn(), before, {})
    edit('one')
    edit('text')
    check(label .. ' no accumulation', drawn(), before, {})
    check(label .. ' notified once', #notices, 1, 2)
    check(label .. ' level', levels[1], vim.log.levels.ERROR, vim.log.levels.DEBUG)
    check(label .. ' names entry', notices[1]:find('fn.markdown_' .. kind .. ' failed', 1, true) ~= nil, true, false)
    check(label .. ' reason', notices[1]:find(reason, 1, true) ~= nil, true, false)
    restore(kind)
  end

  for kind, doc in pairs({ table = 'Draw a Markdown table', code = 'Draw an indented or fenced code block', heading = 'Draw a Markdown heading' }) do
    check('default ' .. kind, registry.is_default('fn.markdown_' .. kind), true, false)
    check('described ' .. kind, vim.startswith(registry.get('fn.markdown_' .. kind).doc, doc), true, false)
  end
  check('default heading', groups(1), { 'StrapsRenderHeading' }, {})
  check('default heading span', groups(9), { 'StrapsRenderHeading', 'StrapsRenderBold' }, { 'StrapsRenderHeading' })

  local parse = require('straps-render.parse')
  local function parsed(source, options)
    return parse({ lines = source, range = { 5, 0, 4 + #source, #source[#source] } }, options or { tables = true, headings = true })
  end
  check('heading element', parsed({ '## a **b**' }), { { kind = 'heading', level = 2, range = { 5, 0, 5, 10 }, text = '## a b',
    spans = { { style = 'Bold', row = 5, start = 5, stop = 10, inner_start = 7, inner_stop = 8 } } } }, {})
  check('code element', parsed({ '```lua', 'x', '```' }), { { kind = 'code', lang = 'lua', lines = { 'x' }, range = { 5, 0, 7, 3 } } }, {})
  local function cell(row, start, stop, text) return { range = { row, start, row, stop }, text = text, spans = {} } end
  check('table element', parsed({ '|a|b|', '|-|-|' }), { { kind = 'table', range = { 5, 0, 6, 5 }, rows = {
    { row = 5, range = { 5, 0, 5, 5 }, prefix = 0, suffix = 0, pipes = { 0, 2, 4 }, separator = false, cells = { cell(5, 1, 2, 'a'),
      cell(5, 3, 4, 'b') } },
    { row = 6, range = { 6, 0, 6, 5 }, prefix = 0, suffix = 0, pipes = { 0, 2, 4 }, separator = true, cells = { cell(6, 1, 2, '-'),
      cell(6, 3, 4, '-') } },
  } } }, {})
  check('seven signs', parsed({ '####### x' })[1].kind, 'text', 'heading')
  check('headings option', parsed({ '# x' }, {})[1].kind, 'text', 'heading')
  check('indented fence', parsed({ '  ```lua', 'x', '  ```' })[1].kind, 'code', 'text')
  check('unclosed fence', parsed({ '```', '**a**', '# x' })[1].unclosed, true, false)
  check('indented row stays in table', #parsed({ '|a|', '|-|', ' |b|' })[1].rows, 3, 2)
  local after_marker = parse({ lines = { '# Inline' }, range = { 5, 24, 5, 32 } }, { headings = true })
  check('range after marker', after_marker[1].range, { 5, 24, 5, 32 }, { 5, 0, 5, 8 })
  local pads = {}
  for _, mark in ipairs(require('straps-render.draw').table(parsed({ '|ab|', '|-|', '|a|' })[1])) do
    if mark[3].virt_text then pads[#pads + 1] = { mark[1], mark[2], mark[3].virt_text[1][1] } end
  end
  check('one column padding', pads, { { 6, 1, '─' }, { 6, 2, '─' }, { 7, 2, ' ' } }, {})
  check('tables option', #parsed({ '|a|', '|-|' }, {}), 2, 1)

  local stock = drawn()
  define('heading', [[return function(element)
    return { { element.range[1], 0, { end_col = element.range[4], hl_group = 'Level' .. element.level } } }
  end]])
  edit('changed')
  check('redefinition reaches text above the edit', groups(1), { 'Level1' }, { 'StrapsRenderHeading' })
  check('redefinition reaches the draft', groups(9), { 'Level1' }, { 'StrapsRenderHeading' })
  restore('heading')
  edit('text')
  check('removal restores the default', drawn(), stock, {})

  registry.define({ name = 'fn.test_group', kind = 'fn', source = 'return function() return "Global" end' }, { scope = 'global' })
  registry.define({ name = 'fn.test_group', kind = 'fn', source = 'return function() return "Session" end' }, { scope = buf })
  define('code', [[return function(element)
    return { { element.range[1], 0, { end_row = element.range[3], hl_group = require('straps.registry').call('fn.test_group') } } }
  end]])
  local other = api.nvim_create_buf(false, true)
  local outer = registry.set_active_scope(other)
  renderer.refresh(buf)
  check('nested call uses the session scope', groups(5), { 'Session' }, { 'Global' })
  check('scope restored', registry.active_scope(), other, buf)
  restore('code')

  registry.set_active_scope(buf)
  define('table', [[
    local default = require('straps.registry').bind('fn.markdown_table')
    return function(element)
      local marks = default(element)
      marks[#marks + 1] = { element.range[1], 0, { line_hl_group = 'Title' } }
      return marks
    end]])
  registry.set_active_scope(other)
  renderer.refresh(buf)
  check('bind chains to the default', #drawn(), #stock + 1, #stock)
  restore('table')

  fails('raise after change', 'table', [[return function(element) element.rows, element.kind = {}, 'text'; error('boom') end]], 'boom')
  check('scope restored after a raise', registry.active_scope(), other, buf)
  local draw = require('straps-render.draw')
  local heading, notify_once, reported = draw.heading, vim.notify_once, nil
  vim.notify_once = function(message) reported = message end
  draw.heading = function() error('draw failed') end
  renderer.refresh(buf)
  draw.heading, vim.notify_once = heading, notify_once
  check('failed pass reported', reported ~= nil and reported:find('draw failed', 1, true) ~= nil, true, false)
  check('scope restored after a failed pass', registry.active_scope(), other, buf)
  renderer.refresh(buf)
  registry.set_active_scope(outer)
  fails('row above', 'heading', [[return function(element)
    return { { element.range[1], 0, { line_hl_group = 'Title' } }, { 0, 0, { line_hl_group = 'Title' } } }
  end]], 'outside the element')
  fails('row below', 'heading', [=[return function(element)
    return { { element.range[1] + 1, 0, { line_hl_group = 'Title' } } }
  end]=], 'outside the element')
  fails('no options', 'heading', [=[return function(element) return { { element.range[1], 0 } } end]=], 'must be a table')
  fails('returned id', 'heading', [[return function(element) return { { element.range[1], 0, { id = 1 } } } end]], 'without id')
  fails('no list', 'code', [[return function() end]], 'expected a list of marks')
  fails('invalid column', 'heading', [[return function(element) return { { element.range[1], 999, {} } } end]], 'out of range')

  define('heading', 'return function() return {} end', 'global')
  registry.remove('fn.markdown_heading', { scope = 'global' })
  renderer.refresh(buf)
  check('removed entry uses the default', drawn(), stock, {})
  vim.notify = notify
  registry.remove('fn.test_group', { scope = 'global' })
  check('entry removed', registry.get('fn.markdown_heading') == nil, true, false)
  require('straps-render.markdown').define()
  check('entry present', registry.get('fn.markdown_heading') ~= nil, true, false)
  renderer.refresh(buf)
  check('entry defined again', drawn(), stock, {})
  check('buffer text unchanged', api.nvim_buf_get_lines(buf, 0, -1, false), lines, {})
  api.nvim_buf_delete(buf, { force = true })
  api.nvim_buf_delete(other, { force = true })
end
