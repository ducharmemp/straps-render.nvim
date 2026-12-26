local styles = { ['**'] = 'Bold', __ = 'Bold', ['*'] = 'Italic', _ = 'Italic', ['~~'] = 'Strike', ['`'] = 'Code' }

local function inline(row, base, text)
  local visible, spans, start, pos = {}, {}, 1, 1
  while true do
    local a = text:find('[*_~`]', pos)
    if not a then break end
    local char = text:sub(a, a)
    local _, b = text:find('%' .. char .. '+', a)
    local token = text:sub(a, b)
    pos = b + 1
    local before = text:sub(a - 1, a - 1)
    if styles[token] and (a == 1 or before:match("[%s%[({'\"]")) then
      local close = text:find(token, pos, true)
      if close and close > pos then
        local after = close + #token
        local body = text:sub(pos, close - 1)
        local boundary = after > #text or text:sub(after, after):match("[%s%])}'\".,:;!?]")
        if boundary and not body:find('^%s') and not body:find('%s$')
            and (char == '`' or not body:find('[\\`*]')) then
          spans[#spans + 1] = { style = styles[token], row = row, start = base + a - 1, stop = base + after - 1,
            inner_start = base + b, inner_stop = base + close - 1 }
          visible[#visible + 1] = text:sub(start, a - 1) .. body
          start, pos = after, after
        end
      end
    end
  end
  return table.concat(visible) .. text:sub(start), spans
end

local function pipes(line)
  if not line or not line:match('^ *|.*| *$') or line:find('\\|') or line:find('\t') then return end
  local cols = {}
  for p in line:gmatch('()|') do cols[#cols + 1] = p - 1 end
  return cols
end

local function parse_table(lines, first, origin)
  local header = pipes(lines[first])
  local sep = header and pipes(lines[first + 1])
  if not sep or #sep ~= #header or sep[1] ~= header[1] then return end
  for j = 2, #sep do
    local cell = vim.trim(lines[first + 1]:sub(sep[j - 1] + 2, sep[j]))
    if not cell:match('^:?%-+:?$') then return end
  end
  local rows, last = {}, first
  for i = first, #lines do
    local cols = pipes(lines[i])
    if not cols or #cols ~= #header or cols[1] ~= header[1] then break end
    local row, cells = origin + i, {}
    for j = 2, #cols do
      local start, stop = cols[j - 1] + 1, cols[j]
      local text, spans = inline(row, start, lines[i]:sub(start + 1, stop))
      cells[j - 1] = { range = { row, start, row, stop }, text = text, spans = spans }
    end
    rows[#rows + 1] = { row = row, pipes = cols, separator = i == first + 1, cells = cells }
    last = i
  end
  return { kind = 'table', range = { origin + first, 0, origin + last, #lines[last] }, rows = rows }, last + 1
end

local function parse_code(lines, first, origin, base, run)
  local pattern = '^ ? ? ?' .. run .. run:sub(1, 1) .. '*%s*$'
  for last = first + 1, #lines do
    if lines[last]:match(pattern) then
      return { kind = 'code', range = { origin + first, base, origin + last, #lines[last] },
        lang = lines[first]:match('^ *' .. run .. '%s*([%w_]+)%s*$'),
        lines = vim.list_slice(lines, first + 1, last - 1) }, last + 1
    end
  end
  return nil, #lines + 1
end

return function(block, options)
  local lines, origin, elements = block.lines, block.range[1] - 1, {}
  local i = 1
  while i <= #lines do
    local line, row = lines[i], origin + i
    local base = i == 1 and block.range[2] or 0
    local run = line:match('^ ? ? ?(```+)[^`]*$') or line:match('^ ? ? ?(~~~+)')
    local element, following
    if run then
      element, following = parse_code(lines, i, origin, base, run)
    elseif options.tables and base == 0 then
      element, following = parse_table(lines, i, origin)
    end
    if not following then
      local marker = options.headings and line:match('^ ? ? ?(#+)%s+')
      local level = marker and #marker <= 6 and #marker or nil
      local text, spans = inline(row, base, line)
      element = { kind = level and 'heading' or 'text', level = level, range = { row, base, row, base + #line },
        text = text, spans = spans }
      following = i + 1
    end
    elements[#elements + 1] = element
    i = following
  end
  return elements
end
