local draw = require('straps-render.draw')
local parse = require('straps-render.parse')
local M = {}
local prose = { preamble = true, user = true, system = true, assistant = true, draft = true }
local names = { table = 'fn.markdown_table', code = 'fn.markdown_code', heading = 'fn.markdown_heading' }
local docs = {
  table = 'Draw a Markdown table in a transcript: aligned columns, cells wrapped to the window width, colored pipes and separator row.',
  code = 'Draw an indented or fenced code block in a transcript.',
  heading = 'Draw a Markdown heading line in a transcript.',
}
local reported = setmetatable({}, { __mode = 'k' })

function M.messages(regions)
  local messages = {}
  for _, region in ipairs(regions) do
    local previous = messages[#messages]
    if previous and previous.inline and not region.inline and previous.marker == region.marker and previous.kind == region.kind then
      local lines = vim.list_extend({ previous.lines[1] }, region.lines)
      messages[#messages] = { kind = region.kind, attrs = region.attrs, marker = region.marker, lines = lines,
        range = { previous.range[1], previous.range[2], region.range[3], region.range[4] } }
    else
      messages[#messages + 1] = region
    end
  end
  return messages
end

function M.matches(block)
  return prose[block.kind] == true
end

function M.define()
  for kind, name in pairs(names) do
    require('straps.registry').define_default({ name = name, kind = 'fn',
      doc = docs[kind] .. ' Takes a parsed element and returns a list of { row, col, extmark options }. See :help straps-render-redefine.',
      source = ("return function(element) return require('straps-render.draw').%s(element) end"):format(kind) })
  end
end

function M.bindings()
  local registry, bound = require('straps.registry'), {}
  for kind, name in pairs(names) do
    if not registry.is_default(name) then bound[kind] = registry.bind(name) end
  end
  return bound
end

local function erase(ctx, ids)
  for i = #ids, 1, -1 do
    vim.api.nvim_buf_del_extmark(ctx.buf, ctx.ns, ids[i])
    ids[i] = nil
  end
end

local function redefined(ctx, fn, element, ids)
  local kind, first, last = element.kind, element.range[1], element.range[3]
  local ok, err = pcall(function()
    local marks = fn(element)
    assert(vim.islist(marks), 'expected a list of marks')
    for _, mark in ipairs(marks) do
      local row, col, opts = mark[1], mark[2], mark[3]
      assert(type(row) == 'number' and row >= first and row <= last, 'mark row is outside the element')
      assert(type(opts) == 'table' and opts.id == nil, 'mark options must be a table without id')
      ids[#ids + 1] = ctx:mark(row, col, opts)
    end
  end)
  if ok then return true end
  erase(ctx, ids)
  if not reported[fn] then
    reported[fn] = true
    vim.notify(('straps-render: %s failed, using the default drawing: %s'):format(names[kind], tostring(err)), vim.log.levels.ERROR)
  end
  return false
end

local function resume(entry, block, opts, same)
  local restarts, defined_before, defined = entry.restarts, entry.defined_before, entry.defined
  local first = restarts[same]
  if not first or first == 1 or defined_before[same] ~= defined then return end
  for i = same + 1, #block.lines do
    if block.lines[i]:find('^[%s>%-+*%d.)]*%[[^%]]*%]:') then return end
  end
  local row = block.range[1] + first - 1
  local restart_data = { refs = entry.refs, defined = defined }
  local tail = parse({ lines = vim.list_slice(block.lines, first), range = { row, 0 } }, opts, restart_data)
  if restart_data.defined ~= defined then return end
  local parsed = entry.parsed
  local kept = #parsed
  while kept > 0 and parsed[kept].range[1] >= row do
    parsed[kept] = nil
    kept = kept - 1
  end
  for i, element in ipairs(tail) do parsed[kept + i] = element end
  for i = #restarts, same + 1, -1 do restarts[i], defined_before[i] = nil, nil end
  for i = same + 1, #block.lines do
    restarts[i], defined_before[i] = first - 1 + restart_data.restarts[i - first + 1], restart_data.defined_before[i - first + 1]
  end
  return kept, row
end

local function fits(cache, bytes)
  return #cache.rows < 2048 and cache.bytes + bytes <= 256 * 1024
end

local function elements(block, ctx, edited)
  local cache, opts = ctx.cache, ctx.options
  if not cache then return parse(block, opts) end
  local row, col, lines = block.range[1], block.range[2], block.lines
  local bytes = #lines - 1
  for _, line in ipairs(lines) do bytes = bytes + #line end
  if not edited and not fits(cache, bytes) then return parse(block, opts) end
  local entry, same, kept, restart = ctx.previous[row], 0
  if entry and (entry.col ~= col or entry.tables ~= opts.tables or entry.headings ~= opts.headings) then entry = nil end
  while entry and same < #lines and lines[same + 1] == entry.lines[same + 1] do same = same + 1 end
  if not entry or same < #lines or same < #entry.lines then
    if entry then kept, restart = resume(entry, block, opts, same) end
    if not kept then
      local restart_data = { refs = {}, defined = 0 }
      entry = { row = row, col = col, tables = opts.tables, headings = opts.headings, parsed = parse(block, opts, restart_data),
        restarts = restart_data.restarts, defined_before = restart_data.defined_before, refs = restart_data.refs,
        defined = restart_data.defined }
    end
    entry.lines, entry.bytes = lines, bytes
  end
  if edited then
    cache.edited = entry
  else
    cache.rows[#cache.rows + 1], cache[row] = row, entry
    cache.bytes = cache.bytes + entry.bytes
  end
  return entry.parsed, kept, restart
end

function M.prepare(state, ctx, start, regions, changed)
  if next(ctx.bindings) then state.cache = nil; return end
  local cache = state.cache or { rows = {}, bytes = 0 }
  local previous = {}
  while #cache.rows > 0 and cache.rows[#cache.rows] >= start do
    local row = table.remove(cache.rows)
    local entry = cache[row]
    previous[row], cache[row] = entry, nil
    cache.bytes = cache.bytes - entry.bytes
  end
  local edited = cache.edited
  if edited and edited.row >= start then
    previous[edited.row] = edited
  elseif edited and fits(cache, edited.bytes) then
    local at = #cache.rows + 1
    while at > 1 and cache.rows[at - 1] > edited.row do at = at - 1 end
    table.insert(cache.rows, at, edited.row)
    cache[edited.row], cache.bytes = edited, cache.bytes + edited.bytes
  end
  state.cache, ctx.cache, ctx.previous, cache.edited = cache, cache, previous, nil
  local block = changed and not ctx.divided and regions[1]
  if not block or not M.matches(block) then return end
  local parsed, kept, restart = elements(block, ctx, true)
  if not restart or restart > changed then kept, restart = 0, nil end
  ctx.reused = { block = block, parsed = parsed, kept = kept }
  return restart
end

local function label(buf, ns, row, col)
  local prefix = vim.api.nvim_buf_get_text(buf, row, 0, row, col, {})[1]
  local size = vim.fn.strdisplaywidth(prefix)
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, { row, 0 }, { row, col }, { details = true })) do
    local details = mark[4]
    if details.ns_id ~= ns then
      if details.conceal == '' and details.end_row == row then
        size = size - vim.fn.strdisplaywidth(prefix:sub(mark[3] + 1, details.end_col))
      end
      if details.virt_text_pos == 'inline' then
        for _, chunk in ipairs(details.virt_text) do size = size + vim.fn.strdisplaywidth(chunk[1]) end
      end
    end
  end
  return math.max(0, size)
end

local function on_marker(block, element)
  return block.range[2] > 0 and element.range[1] == block.range[1]
end

function M.relabeled(buf, ns, record)
  local row, col = record.block.range[1], record.block.range[2]
  return record.label ~= nil and row < vim.api.nvim_buf_line_count(buf) and record.label ~= label(buf, ns, row, col)
end

local function place(ctx, block, index, element, wrap)
  local ids, kind, fn = {}, element.kind, ctx.bindings[element.kind]
  local function sized(target)
    if kind ~= 'table' then return target end
    target.width, target.wrap = ctx.width, wrap
    if on_marker(block, target) then
      local size = label(ctx.buf, ctx.ns, block.range[1], block.range[2])
      target.rows[1].label = ctx.width and size % ctx.width or size
    end
    return target
  end
  if not fn or not redefined(ctx, fn, sized(element), ids) then
    local source = fn and parse(block, ctx.options)[index] or element
    for _, mark in ipairs(draw[kind](sized(source))) do ids[#ids + 1] = ctx:mark(mark[1], mark[2], mark[3]) end
  end
  return ids
end

function M.redraw(ctx, record, source)
  erase(ctx, record.ids)
  if record.label then record.label = label(ctx.buf, ctx.ns, record.block.range[1], record.block.range[2]) end
  local element = ctx.bindings.table and parse(record.block, ctx.options)[record.index] or record.element
  record.source, record.ids = source, place(ctx, record.block, record.index, element, record.wrap and not source)
end

function M.render(block, ctx)
  local reused = ctx.reused
  local parsed, kept = nil, 0
  if reused and reused.block == block then parsed, kept = reused.parsed, reused.kept else parsed = elements(block, ctx) end
  for i = kept + 1, #parsed do
    local element = parsed[i]
    if element.kind == 'table' then
      local first, last, wrap = element.range[1], element.range[3], ctx.wrap and block.kind ~= 'draft'
      local source = ctx.revealed(first, last)
      ctx.tables[#ctx.tables + 1] = { first = first, last = last, block = block, index = i, element = element, wrap = wrap, source = source,
        label = on_marker(block, element) and label(ctx.buf, ctx.ns, block.range[1], block.range[2]) or nil,
        ids = place(ctx, block, i, element, wrap and not source) }
    elseif element.kind ~= 'code' or ctx.options.code_blocks then
      place(ctx, block, i, element)
    end
  end
end

return M
