local M, sections, order, buffers, switches = {}, {}, {}, {}, {}

local function report(name, err)
  vim.notify_once(('straps-render: section %s: %s'):format(name, tostring(err)), vim.log.levels.ERROR)
end

local running = false
local function call(fn, ...)
  local outer = running
  running = true
  local result = { pcall(fn, ...) }
  running = outer
  return unpack(result, 1, 3)
end

function M.outside()
  assert(not running, 'not allowed inside find or drawn of a section; use vim.schedule')
end

local function active(name)
  return switches[name] ~= false
end

local function locate(block, failed)
  for _, name in ipairs(order) do
    if active(name) and not failed[name] then
      local ok, first, last = call(sections[name].find, block)
      if not ok then
        report(name, first)
      elseif first ~= nil then
        local low, high = block.range[1], block.range[3]
        local whole = type(first) == 'number' and type(last) == 'number' and first % 1 == 0 and last % 1 == 0
        if whole and low <= first and first <= last and last <= high then return name, first, last end
        report(name, 'find must return the first and the last row of lines inside the block')
      end
    end
  end
end

local function part(block, first, last)
  if last < first then return end
  local start = block.range[1]
  local lines = vim.list_slice(block.lines, first - start + 1, last - start + 1)
  local col = first == start and block.range[2] or 0
  return vim.tbl_extend('force', block, { lines = lines, range = { first, col, last, (last == first and col or 0) + #lines[#lines] } })
end

local function divide(regions, matches, failed)
  local divided, owned = {}, {}
  for _, block in ipairs(regions) do
    local name, first, last
    if matches(block) then name, first, last = locate(block, failed) end
    if name then
      owned[#owned + 1] = { name = name, first = first, last = last }
      divided[#divided + 1] = part(block, block.range[1], first - 1)
      divided[#divided + 1] = part(block, last + 1, block.range[3])
    else
      divided[#divided + 1] = block
    end
  end
  return divided, owned
end

function M.configure(options)
  switches = options or {}
end

function M.add(name, spec)
  assert(type(name) == 'string' and name ~= '', 'expected a section name')
  assert(type(spec) == 'table' and type(spec.find) == 'function' and type(spec.drawn) == 'function',
    'expected a section with the functions find and drawn')
  local replaced = sections[name]
  if replaced then
    for buf in pairs(buffers) do
      local ok, err = call(replaced.drawn, buf, {})
      if not ok then report(name, err) end
    end
  else
    order[#order + 1] = name
  end
  sections[name] = { find = spec.find, drawn = spec.drawn }
  for _, state in pairs(buffers) do state.failed[name] = nil end
end

function M.retry(buf)
  if buffers[buf] then buffers[buf].failed = {} end
end

function M.parts(buf, regions, matches)
  local state = buffers[buf]
  return state and state.drawn and divide(regions, matches, state.failed) or regions
end

function M.take(buf, regions, start, matches)
  local state = buffers[buf] or { failed = {}, owned = {} }
  buffers[buf] = state
  local divided, found = divide(regions, matches, state.failed)
  while #state.owned > 0 and state.owned[#state.owned].first >= start do table.remove(state.owned) end
  vim.list_extend(state.owned, found)
  return divided, regions[1] ~= nil and divided[1] ~= regions[1]
end

function M.finish(buf, drawn)
  local state = buffers[buf] or { failed = {}, owned = {} }
  buffers[buf], state.drawn = state, drawn
  if not drawn then state.owned = {} end
  local failure = false
  for _, name in ipairs(order) do
    if active(name) then
      local ranges = {}
      for _, range in ipairs(state.owned) do
        if range.name == name then ranges[#ranges + 1] = { range.first, range.last } end
      end
      local ok, err = call(sections[name].drawn, buf, ranges)
      if buffers[buf] ~= state then return false end
      if not ok and not state.failed[name] then
        state.failed[name], failure = true, true
        report(name, err)
      end
    end
  end
  return failure
end

function M.release(buf)
  if not buffers[buf] then return end
  M.finish(buf, false)
  buffers[buf] = nil
end

return M
