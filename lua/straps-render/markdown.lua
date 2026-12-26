local draw = require('straps-render.draw')
local parse = require('straps-render.parse')
local M = {}
local prose = { preamble = true, user = true, system = true, assistant = true, draft = true }
local names = { table = 'fn.markdown_table', code = 'fn.markdown_code', heading = 'fn.markdown_heading' }
local docs = {
  table = 'Draw a Markdown table in a transcript: aligned columns and colored pipes.',
  code = 'Draw a fenced code block in a transcript with the colors of its language.',
  heading = 'Draw a Markdown heading line in a transcript.',
}
local reported = setmetatable({}, { __mode = 'k' })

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

function M.render(block, ctx)
  for i, element in ipairs(parse(block, ctx.options)) do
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
