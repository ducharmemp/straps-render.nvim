local chars = require('straps-render.inline.characters')
local links = require('straps-render.inline.links')
local html = require('straps-render.inline.html')
local M = { definition = links.definition, decode = chars.decode, tag = html.tag }

local function leaf(s, i, after, kind, literal)
  return { start = i - 1, stop = after - 1, kind = kind or 'text', literal = literal or s:sub(i, after - 1) }
end

local function take(nodes, index)
  local children = {}
  for i = index + 1, #nodes do
    children[i - index], nodes[i] = nodes[i], nil
  end
  return children
end

local function match(open, close)
  if open.marker ~= close.marker then return false end
  if open.marker == '~' then return open.width == close.width end
  return not (open.right or close.left) or (open.width + close.width) % 3 ~= 0 or open.width % 3 == 0
end

local function emphasis(input)
  local out, stack = {}, {}
  for _, node in ipairs(input) do
    local marker = node.marker
    while node.right and node.start < node.stop do
      local index = #stack
      while index > 0 and not match(out[stack[index]], node) do index = index - 1 end
      if index == 0 then break end
      local pos = stack[index]
      local open = out[pos]
      local width = math.min(2, open.stop - open.start, node.stop - node.start)
      local wrapper = {
        kind = marker == '~' and 'strike' or width == 2 and 'strong' or 'emph',
        start = open.stop - width, inner_start = open.stop, inner_stop = node.start, stop = node.start + width,
        children = take(out, pos),
      }
      for j = #stack, index + 1, -1 do stack[j] = nil end
      open.stop, node.start = wrapper.start, wrapper.stop
      if open.stop == open.start then
        stack[index], out[pos] = nil, nil
      else
        open.literal = open.literal:sub(1, -width - 1)
      end
      node.literal = node.literal:sub(width + 1)
      out[#out + 1] = wrapper
    end
    if node.start < node.stop then
      out[#out + 1] = node
      if node.left then stack[#stack + 1] = #out end
    end
  end
  return out
end

local function code(s, i, ticks, cell)
  local after = s:match('^`+()', i)
  local width = after - i
  if ticks[width] == false then return leaf(s, i, after) end
  local j, last = s:find('`+', after)
  while j and last - j + 1 ~= width do j, last = s:find('`+', last + 1) end
  if not j then
    ticks[width] = false
    return leaf(s, i, after)
  end
  local literal = s:sub(after, j - 1):gsub('\n', ' ')
  if cell then literal = literal:gsub('\\|', '|') end
  local trim = literal:find('^ .* $') and literal:find('[^ ]') and 1 or 0
  if trim == 1 then literal = literal:sub(2, -2) end
  local node = leaf(s, i, last + 1, 'code', literal)
  node.inner_start, node.inner_stop = after - 1 + trim, j - 1 - trim
  return node
end

local function delimiter(s, i, marker)
  local after = s:match('^%' .. marker .. '+()', i)
  local node = leaf(s, i, after)
  if marker ~= '~' or after - i <= 2 then
    node.marker, node.width = marker, after - i
    node.left, node.right = chars.flanking(s, i, after, marker)
  end
  return node
end

local function close_link(s, i, nodes, brackets, refs)
  local open = table.remove(brackets)
  if not open or open.inactive then return end
  local url, title, after = links.resolve(s, open.bracket, i + 1, refs)
  if not url then return end
  local children = emphasis(take(nodes, open.index))
  nodes[open.index] = nil
  if not open.image then
    for _, parent in ipairs(brackets) do
      if not parent.image then parent.inactive = true end
    end
  end
  return {
    kind = open.image and 'image' or 'link', start = open.start, stop = after - 1,
    inner_start = open.bracket, inner_stop = i - 1, children = children, destination = url, title = title,
  }
end

local function parse(s, refs, gfm, cell, matched, collect)
  local nodes, brackets, ticks = {}, {}, {}
  local i, plain = 1, 1
  local function flush()
    if i > plain then nodes[#nodes + 1] = leaf(s, plain, i) end
  end
  while i <= #s do
    local c, node = s:sub(i, i)
    if c == '`' then
      node = code(s, i, ticks, cell)
    elseif c == '\\' and s:match('^\\%p', i) then
      node = leaf(s, i, i + 2, 'text', s:sub(i + 1, i + 1))
    elseif c == '&' then
      local literal, after = chars.entity(s, i)
      if literal then node = leaf(s, i, after, 'text', literal) end
    elseif c == '<' then
      node = html.angle(s, i, gfm)
    elseif c == '*' or c == '_' or gfm and c == '~' then
      if gfm and c == '_' and #brackets == 0 then node = html.extended(s, i) end
      node = node or delimiter(s, i, c)
    elseif c == '[' or s:sub(i, i + 1) == '![' then
      local bracket = c == '[' and i or i + 1
      local index = #nodes + (plain < i and 2 or 1)
      brackets[#brackets + 1] = { index = index, bracket = bracket, start = i - 1, image = c == '!' }
      node = leaf(s, i, bracket + 1)
    elseif c == ']' and #brackets > 0 then
      flush()
      plain = i
      if collect then matched[brackets[#brackets].bracket] = true end
      node = close_link(s, i, nodes, brackets, refs or {})
    elseif c == '\n' or s:sub(i, i + 1) == '\\\n' then
      local newline = c == '\n' and i or i + 1
      local after = s:match('^[ \t]*()', newline + 1)
      while c == '\n' and i > plain and s:sub(i - 1, i - 1) == ' ' do i = i - 1 end
      local hard = c == '\\' or newline - i >= 2
      node = leaf(s, i, after, hard and 'linebreak' or 'softbreak', '\n')
    elseif gfm and c:find('[%w.+%-]') and (#brackets == 0 or not collect and not matched[brackets[#brackets].bracket]) then
      node = html.extended(s, i)
    end
    if node then
      flush()
      nodes[#nodes + 1] = node
      i, plain = node.stop + 1, node.stop + 1
    else
      i = i + 1
    end
  end
  flush()
  return emphasis(nodes)
end

function M.parse(s, refs, gfm, cell)
  local matched = {}
  if gfm and s:find('[', 1, true) and (s:find('://', 1, true) or s:find('@', 1, true) or s:find('[Ww][Ww][Ww]%.')) then
    parse(s, refs, gfm, cell, matched, true)
  end
  return parse(s, refs, gfm, cell, matched, false)
end
return M
