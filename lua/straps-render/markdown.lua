local draw = require('straps-render.draw')
local parse = require('straps-render.parse')
local M = {}
local prose = { preamble = true, user = true, system = true, assistant = true, draft = true }
local names = { table = 'fn.markdown_table', code = 'fn.markdown_code', heading = 'fn.markdown_heading' }
local docs = {
  table = 'Draw a Markdown table in a transcript: aligned columns and colored pipes.',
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
      messages[#messages] = { kind = region.kind, marker = region.marker, lines = lines,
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

local function redefined(ctx, fn, element)
  local kind, first, last, ids = element.kind, element.range[1], element.range[3], {}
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
  for _, id in ipairs(ids) do vim.api.nvim_buf_del_extmark(ctx.buf, ctx.ns, id) end
  if not reported[fn] then
    reported[fn] = true
    vim.notify(('straps-render: %s failed, using the default drawing: %s'):format(names[kind], tostring(err)), vim.log.levels.ERROR)
  end
  return false
end

function M.prepare(state, ctx, start)
  if next(ctx.bindings) then state.cache = nil; return end
  local cache = state.cache or { rows = {}, bytes = 0 }
  local previous = {}
  while #cache.rows > 0 and cache.rows[#cache.rows] >= start do
    local row = table.remove(cache.rows)
    local entry = cache[row]
    previous[row], cache[row] = entry, nil
    cache.bytes = cache.bytes - entry.bytes
  end
  state.cache, ctx.cache, ctx.previous = cache, cache, previous
end

local function elements(block, ctx)
  local cache, opts = ctx.cache, ctx.options
  if not cache or #cache.rows >= 2048 then return parse(block, opts) end
  local row, col = block.range[1], block.range[2]
  local entry = ctx.previous[row]
  local source = table.concat(block.lines, '\n')
  if cache.bytes + #source > 256 * 1024 then return parse(block, opts) end
  if not entry or entry.col ~= col or entry.source ~= source or entry.tables ~= opts.tables or entry.headings ~= opts.headings then
    entry = { source = source, bytes = #source, col = col, tables = opts.tables, headings = opts.headings, parsed = parse(block, opts) }
  end
  cache.rows[#cache.rows + 1], cache[row] = row, entry
  cache.bytes = cache.bytes + entry.bytes
  return entry.parsed
end

function M.render(block, ctx)
  for i, element in ipairs(elements(block, ctx)) do
    local kind = element.kind
    if kind ~= 'code' or ctx.options.code_blocks then
      local fn = ctx.bindings[kind]
      if not fn or not redefined(ctx, fn, element) then
        local source = fn and parse(block, ctx.options)[i] or element
        for _, mark in ipairs(draw[kind](source)) do ctx:mark(mark[1], mark[2], mark[3]) end
      end
    end
  end
end

return M
