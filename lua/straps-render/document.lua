local block = require('straps-render.block')
local inline = require('straps-render.inline')

local function advance(cursor, n)
  cursor.col, cursor.column = cursor.col + n, cursor.column + n
end

local function spaces(cursor, limit)
  local start = cursor.column
  while cursor.column - start < limit do
    if cursor.pad > 0 then
      cursor.pad, cursor.column = cursor.pad - 1, cursor.column + 1
    else
      local byte = cursor.raw:byte(cursor.col + 1)
      if byte == 9 then
        cursor.pad, cursor.col = 4 - cursor.column % 4, cursor.col + 1
      elseif byte == 32 then
        advance(cursor, 1)
      else
        break
      end
    end
  end
  return cursor.column - start
end

local function indent(cursor)
  local next = { raw = cursor.raw, line = cursor.line, col = cursor.col, column = cursor.column, pad = cursor.pad }
  return next, spaces(next, math.huge), next.raw:sub(next.col + 1)
end

local function source(cursor, text)
  return { line = cursor.line, col = cursor.col, text = text or string.rep(' ', cursor.pad) .. cursor.raw:sub(cursor.col + 1) }
end

local function join(parts)
  local lines = {}
  for i, part in ipairs(parts) do lines[i] = part.text end
  return table.concat(lines, '\n')
end

local function references(node, state)
  local refs, parts = state.refs, node.source
  if not parts[1].text:find('^%[') then return true end
  local text = join(parts) .. '\n'
  local first, consumed = 1, 0
  while text:find('^%[') do
    local label, destination, title, bytes = inline.definition(text)
    if not label then break end
    if not refs[label] then refs[label], state.defined = { destination = destination, title = title }, state.defined + 1 end
    text = text:sub(bytes + 1)
    consumed = consumed + bytes
    while parts[first] and consumed >= #parts[first].text + 1 do
      consumed = consumed - #parts[first].text - 1
      first = first + 1
    end
  end
  if first > #parts then return false end
  if first > 1 then
    node.source = {}
    for i = first, #parts do node.source[#node.source + 1] = parts[i] end
    node.first, node.col = parts[first].line, parts[first].col
  end
  return true
end

local function task(parent, node)
  local part = node.source[1]
  local mark, stop = part.text:match('^%[([ xX\t])%][ \t]+()')
  if not mark and #node.source > 1 then mark, stop = part.text:match('^%[([ xX\t])%]()$') end
  if not mark then return end
  parent.checked, parent.task_col, parent.marker_stop = mark:lower() == 'x', part.col, part.col + 3
  part.col, part.text = part.col + stop - 1, part.text:sub(stop)
end

local function append(parent, node)
  local children = parent.children
  local last = children[#children]
  if node.kind == 'item' then
    if not last or last.kind ~= 'list' or last.delimiter ~= node.delimiter then
      last = { kind = 'list', children = {}, tight = true, first = node.first, col = node.col, delimiter = node.delimiter,
        ordered = node.start ~= nil, start = node.start }
      children[#children + 1] = last
    elseif last.last + 1 < node.first then
      last.tight = false
    end
    if node.loose then last.tight = false end
    for i = 2, #node.children do
      if node.children[i - 1].last + 1 < node.children[i].first then last.tight = false end
    end
    last.children[#last.children + 1], last.last = node, node.last
  else
    children[#children + 1] = node
  end
  parent.last = math.max(parent.last or 0, node.last)
end

local disallowed = { title = true, textarea = true, style = true, xmp = true, iframe = true, noembed = true,
  noframes = true, script = true, plaintext = true }

local function filter(slash, name, boundary)
  if disallowed[name:lower()] then return '&lt;' .. slash .. name .. boundary end
end

local function finish(state)
  local node, parent = state.leaf, state.stack[#state.stack]
  if not node then return end
  state.leaf = nil
  local parts = node.source
  if node.kind == 'paragraph' then
    if parent.kind == 'item' and (#parent.children > 0 or parent.definition) and parent.last + 1 < node.first then
      parent.loose = true
    end
    if not references(node, state) then
      if parent.kind == 'item' then parent.definition = true end
      parent.last = math.max(parent.last or 0, node.last)
      return
    end
    if state.gfm and parent.kind == 'item' and #parent.children == 0 then task(parent, node) end
  elseif node.kind == 'code' or node.kind == 'html' then
    if node.kind == 'code' and not node.fenced then
      while #parts > 0 and not parts[#parts].text:find('[^ \t]') do parts[#parts] = nil end
      node.last = parts[#parts].line
    end
    node.literal = #parts > 0 and join(parts) .. '\n' or ''
    if state.gfm and node.kind == 'html' then
      node.filtered = node.literal:gsub('<(/?)(%a+)([%s/>])', filter)
    end
  end
  append(parent, node)
end

local function close(state, depth)
  finish(state)
  local stack = state.stack
  for i = #stack, depth + 1, -1 do
    append(stack[i - 1], stack[i])
    stack[i] = nil
  end
end

local function quote(node, cursor)
  local marker = { line = cursor.line, col = cursor.col, marker_stop = cursor.col + 1 }
  node.markers[#node.markers + 1], node.last = marker, cursor.line
  advance(cursor, 1)
  spaces(cursor, 1)
end

local function containers(stack, cursor)
  for i = 2, #stack do
    local node = stack[i]
    local next, width, text = indent(cursor)
    if node.kind == 'quote' then
      if width > 3 or text:sub(1, 1) ~= '>' then return i - 1 end
      quote(node, next)
      cursor.col, cursor.column, cursor.pad = next.col, next.column, next.pad
    elseif width >= node.padding then
      spaces(cursor, node.padding)
    elseif text ~= '' or node.empty then
      return i - 1
    end
  end
  return #stack
end

local function extend(node, part)
  node.source[#node.source + 1], node.last = part, part.line
end

local function start_table(state, header, rows, align, strict)
  local node = state.leaf
  if node and node.kind == 'paragraph' and #node.source > 1 then
    table.remove(node.source)
    node.last = node.source[#node.source].line
    finish(state)
    if #state.stack == 1 and header.col == 0 and not block.open(header.text, false) then
      state.restart, state.defined_before = header.line, state.defined
    end
  end
  state.leaf = { kind = 'table', rows = rows, align = align, first = header.line, col = header.col, last = rows[2].line,
    header = header.text, lenient = not strict, ruled = rows[2].separator }
end

local function detach(state, part)
  local node, header = state.leaf, state.leaf.joined_source
  local rows, align = block.table(header, part)
  local strict = rows ~= nil
  if not rows then rows, align = block.lenient(header, part) end
  if not rows or not rows[2].separator then return false end
  node.rows[#node.rows], node.last = nil, node.before
  finish(state)
  if #state.stack == 1 and header.col == 0 then state.restart, state.defined_before = header.line, state.defined end
  start_table(state, header, rows, align, strict)
  return true
end

local function add_separator(node, part)
  if not node.lenient or node.ruled then return false end
  local rule, align = block.separator(part, #node.align)
  if not rule then return false end
  node.rows[#node.rows + 1], node.last, node.ruled, node.align = rule, part.line, true, align
  return true
end

local function continue_leaf(state, cursor, next, width, text)
  local node = state.leaf
  if node.kind == 'html' then
    if node.stop == 'blank' and text == '' then return false end
    extend(node, source(cursor))
    if block.ends_html(text, node.stop) then finish(state) end
  elseif node.kind == 'code' then
    if node.fenced then
      local fence = node.fence
      if width < 4 and text:find('^' .. fence .. fence:sub(1, 1) .. '*[ \t]*$') then
        node.closed, node.last = true, cursor.line
        finish(state)
        return true
      end
      spaces(cursor, node.indent)
    else
      if width < 4 and text ~= '' then return false end
      spaces(cursor, 4)
    end
    extend(node, source(cursor))
  elseif node.kind == 'table' then
    if text == '' or (width < 4 and block.open(text, false)) then return false end
    local belongs = text:find('|', 1, true) and (not node.lenient or block.piped(text))
    if state.lenient and block.piped(node.header) and not belongs then return false end
    local part = source(next, text)
    if node.joined == #node.rows and detach(state, part) then return true end
    if not add_separator(node, part) then node.rows[#node.rows + 1], node.last = block.row(part, #node.align, state.lenient), cursor.line end
  elseif width < 4 and (text:find('^=+[ \t]*$') or text:find('^%-+[ \t]*$')) then
    if not references(node, state) then state.leaf = nil return false end
    node.kind, node.level, node.last = 'heading', text:sub(1, 1) == '=' and 1 or 2, cursor.line
    finish(state)
  elseif state.gfm then
    local header, part = node.source[#node.source], source(next, text)
    local rows, align
    if width < 4 then rows, align = block.table(header, part) end
    local strict = rows ~= nil
    if not rows and state.lenient then rows, align = block.lenient(header, part) end
    if not rows then return false end
    start_table(state, header, rows, align, strict)
  else
    return false
  end
  return true
end

local function hold(state)
  local node = state.leaf
  if not state.lenient or not node or node.held then return false end
  if node.kind == 'paragraph' then
    local header = node.source[#node.source]
    node.held = block.piped(header.text) and select(2, block.row(header)) > 1
  elseif node.kind == 'table' then
    node.held = block.piped(node.header)
  end
  return node.held
end

local function rejoin(state, next, width, text)
  local node = state.leaf
  node.held = nil
  if width > 3 or not block.piped(text) then return false end
  local part = source(next, text)
  if node.kind == 'paragraph' then
    local header = node.source[#node.source]
    local rows, align = block.table(header, part)
    local strict = rows ~= nil
    if not rows then rows, align = block.lenient(header, part) end
    if not rows or not rows[2].separator then return false end
    start_table(state, header, rows, align, strict)
  else
    if node.joined == #node.rows and detach(state, part) or add_separator(node, part) then return true end
    local row, count = block.row(part, #node.align, true)
    if count ~= #node.align then return false end
    node.rows[#node.rows + 1], node.last = row, part.line
    node.joined, node.joined_source, node.before = #node.rows, part, node.rows[#node.rows - 1].line
  end
  return true
end

local function lazy(state, depth, text)
  local node, stack = state.leaf, state.stack
  if not state.lenient or not node or not block.piped(text) then return false end
  for i = depth + 1, #stack do
    if stack[i].kind ~= 'item' then return false end
  end
  if node.kind == 'table' then return block.piped(node.header) end
  return node.kind == 'paragraph' and block.piped(node.source[#node.source].text)
end

local function open_item(node, cursor, width, marker)
  node.children, node.delimiter = {}, marker:sub(-1)
  node.start = tonumber(marker:sub(1, -2))
  node.marker_stop = cursor.col + #marker
  advance(cursor, #marker)
  local _, gap, text = indent(cursor)
  node.empty = text == ''
  if gap > 4 or node.empty then gap = 1 end
  node.padding = width + #marker + gap
  spaces(cursor, gap)
end

local function line(state, cursor)
  local stack = state.stack
  local depth = containers(stack, cursor)
  local next, width, text = indent(cursor)
  if state.leaf and state.leaf.held then
    if (depth == #stack or lazy(state, depth, text)) and rejoin(state, next, width, text) then return end
    finish(state)
  elseif depth == #stack and text == '' and hold(state) then
    return
  end
  if state.leaf and (depth == #stack or lazy(state, depth, text)) and continue_leaf(state, cursor, next, width, text) then return end
  local paragraph = state.leaf and state.leaf.kind == 'paragraph'
  local sibling = stack[depth + 1] and stack[depth + 1].kind == 'item'
  if paragraph and text ~= '' and (width >= 4 or not block.open(text, true, sibling)) then
    extend(state.leaf, source(next, text))
    return
  end
  close(state, depth)
  while text ~= '' do
    local kind, marker
    if width >= 4 then kind = 'code' else kind, marker = block.open(text, false) end
    local node = { kind = kind or 'paragraph', first = cursor.line, last = cursor.line, col = next.col }
    if #stack == 1 then state.restart, state.defined_before = cursor.line, state.defined end
    stack[#stack].empty = false
    if kind == 'quote' or kind == 'item' then
      if kind == 'quote' then
        node.children, node.markers, node.marker_stop = {}, {}, next.col + 1
        quote(node, next)
      else
        open_item(node, next, width, marker)
      end
      stack[#stack + 1] = node
      cursor = next
      next, width, text = indent(cursor)
    else
      state.leaf, node.source = node, {}
      if kind == 'code' then
        node.fenced, node.closed, node.info = marker ~= nil, false, ''
        if marker then
          node.indent, node.fence = width, marker
          node.info = inline.decode(text:sub(#marker + 1):match('^%s*(.-)%s*$'))
        else
          spaces(cursor, 4)
          extend(node, source(cursor))
        end
      elseif kind == 'html' then
        node.stop = marker
        extend(node, source(cursor))
        if block.ends_html(text, marker) then finish(state) end
      elseif kind == 'heading' then
        node.level, node.marker_stop = marker, next.col + marker
        local body = text:sub(marker + 1):gsub('[ \t]+#+[ \t]*$', ''):gsub('[ \t]+$', '')
        advance(next, marker + #body:match('^[ \t]*'))
        extend(node, source(next, body:gsub('^[ \t]+', '')))
        finish(state)
      elseif kind == 'rule' then
        finish(state)
      else
        extend(node, source(next, text))
      end
      return
    end
  end
end

local function spans(node, state, cell)
  local parts = node.source
  local last = parts[#parts]
  last.text = last.text:gsub('[ \t]+$', '')
  node.spans = inline.parse(join(parts), state.refs, state.gfm, cell)
end

return function(lines, gfm, restart_data, lenient)
  local root = { children = {} }
  local state = { stack = { root }, refs = {}, defined = 0, gfm = gfm, lenient = lenient }
  if restart_data then state.refs, state.defined = restart_data.refs, restart_data.defined end
  local restarts, defined_before = {}, {}
  for i, raw in ipairs(lines) do
    line(state, { raw = raw, line = i, col = 0, column = 0, pad = 0 })
    if restart_data then
      local open = state.leaf or #state.stack > 1
      restarts[i], defined_before[i] = open and state.restart or i + 1, open and state.defined_before or state.defined
    end
  end
  close(state, 1)
  if restart_data then
    restart_data.restarts, restart_data.defined_before, restart_data.defined = restarts, defined_before, state.defined
  end
  local pending = { root }
  while #pending > 0 do
    local node = table.remove(pending)
    if node.children then
      for _, child in ipairs(node.children) do pending[#pending + 1] = child end
    elseif node.kind == 'paragraph' or node.kind == 'heading' then
      spans(node, state)
    elseif node.kind == 'table' then
      for _, row in ipairs(node.rows) do
        if not row.separator then
          for _, cell in ipairs(row) do spans(cell, state, true) end
        end
      end
    end
  end
  return root.children
end
