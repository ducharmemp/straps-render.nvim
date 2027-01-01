local inline = require('straps-render.inline')
local M = {}

local tags = {}
for tag in ([=[address article aside base basefont blockquote body caption center col colgroup dd details dialog dir div dl dt
fieldset figcaption figure footer form frame frameset h1 h2 h3 h4 h5 h6 head header hr html iframe legend li link main menu
menuitem nav noframes ol optgroup option p param search section summary table tbody td tfoot th thead title tr track ul]=]):gmatch('%S+') do
  tags[tag] = true
end

function M.html(text, interrupt)
  if text:sub(1, 1) ~= '<' then return end
  if text:sub(1, 4) == '<!--' then return '-->' end
  if text:sub(1, 2) == '<?' then return '?>' end
  if text:sub(1, 9) == '<![CDATA[' then return ']]>' end
  if text:find('^<!%a') then return '>' end
  local tag, rest = text:lower():match('^</?([a-z0-9]+)(.*)')
  if tag then
    local boundary = rest == '' or rest:find('^[ \t>]')
    if boundary and text:sub(2, 2) ~= '/' and (tag == 'pre' or tag == 'script' or tag == 'style' or tag == 'textarea') then
      return 'raw'
    end
    if tags[tag] and (boundary or rest:sub(1, 2) == '/>') then return 'blank' end
    if not interrupt then
      local stop = inline.tag(text, 1)
      if stop and not text:find('[^ \t]', stop) then return 'blank' end
    end
  end
end

function M.ends_html(text, stop)
  if stop == 'blank' then return false end
  if stop ~= 'raw' then return text:find(stop, 1, true) end
  local lower = text:lower()
  return lower:find('</pre>') or lower:find('</script>') or lower:find('</style>') or lower:find('</textarea>')
end

function M.open(text, interrupt, sibling)
  local c = text:sub(1, 1)
  if c == '>' then return 'quote' end
  if c == '#' then
    local hashes, tail = text:match('^(#+)(.*)')
    if #hashes <= 6 and (tail == '' or tail:find('^[ \t]')) then return 'heading', #hashes end
  elseif c == '`' or c == '~' then
    local fence, info = text:match('^(' .. c .. c .. c .. '+)(.*)')
    if fence and (c == '~' or not info:find('`')) then return 'code', fence end
  elseif c == '<' then
    local stop = M.html(text, interrupt)
    if stop then return 'html', stop end
  elseif c == '-' or c == '_' or c == '*' then
    if not text:find('[^' .. c .. ' \t]') and #text:gsub('[ \t]', '') >= 3 then return 'rule' end
  end
  local marker = text:match('^([*+%-])') or text:match('^(%d+[.)])')
  if not marker or #marker > 10 or text:find('^[^ \t]', #marker + 1) then return end
  if interrupt and not sibling then
    if #marker > 1 and tonumber(marker:sub(1, -2)) ~= 1 then return end
    if not text:find('[^ \t]', #marker + 1) then return end
  end
  return 'item', marker
end

local function cell(row, src, first, last)
  local text = src.text:sub(first, last)
  local space = text:match('^[ \t]*')
  local part = { line = src.line, col = src.col + first - 1 + #space, text = text:sub(#space + 1):gsub('[ \t]+$', '') }
  row[#row + 1] = { start = src.col + first - 1, stop = src.col + last, source = { part } }
end

local function code(text)
  local inside, pos = {}, 1
  while true do
    local first, last = text:find('`+', pos)
    if not first then return inside end
    local from, run = last + 1, last - first
    pos = last + 1
    while true do
      local start, stop = text:find('`+', from)
      if not start then break end
      if stop - start == run then
        for i = last + 1, start - 1 do inside[i] = true end
        pos = stop + 1
        break
      end
      from = stop + 1
    end
  end
end

local function split(src, width, inside)
  local text, start, count = src.text, 1, 0
  local row = { line = src.line, pipes = {} }
  local function add(last)
    count = count + 1
    if not width or #row < width then cell(row, src, start, last) end
  end
  for i in text:gmatch('()|') do
    if not inside[i] and (i == 1 or text:sub(i - 1, i - 1) ~= '\\') then
      row.pipes[#row.pipes + 1] = src.col + i - 1
      if i > 1 then add(i - 1) end
      start = i + 1
    end
  end
  if text:find('[^ \t]', start) then add(#text) end
  while width and #row < width do cell(row, src, #text + 1, #text) end
  return row, count
end

function M.row(src, width, lenient)
  local row, count = split(src, width, {})
  if lenient and width and count > width then return split(src, width, code(src.text)) end
  return row, count
end

function M.table(header, separator, narrow)
  if not separator.text:find('^[:|%-]') or separator.text:find('[^:|%-%t ]') then return end
  local head, rule = narrow or M.row(header), M.row(separator)
  if #head == 0 or #head ~= #rule or #head.pipes + #rule.pipes == 0 then return end
  local align = {}
  for i, value in ipairs(rule) do
    local text = value.source[1].text
    if not text:find('^:?%-+:?$') then return end
    local left, right = text:sub(1, 1) == ':', text:sub(-1) == ':'
    align[i] = left and (right and 'center' or 'left') or right and 'right' or false
  end
  rule.separator = true
  return { head, rule }, align
end

function M.piped(text)
  return text:sub(1, 1) == '|'
end

function M.separator(src, width)
  local row = M.row(src)
  local found, strict, shortest = false, #row == width, '%-%-'
  for _, value in ipairs(row) do
    if value.source[1].text == '' then shortest = '%-%-%-' end
  end
  for _, value in ipairs(row) do
    local text = value.source[1].text
    strict = strict and text:find('^:?%-+:?$') ~= nil
    if text ~= '' then
      local dashes = text:gsub('—', '-'):gsub('–', '-'):gsub('─', '-'):gsub('━', '-'):gsub('=', '-')
      if not dashes:find('^[:%-+ ]+$') or not dashes:find(shortest) then return end
      found = true
    end
  end
  if not found then return end
  local rule, align = M.row(src, width), {}
  for i, value in ipairs(rule) do
    local text = value.source[1].text
    local left, right = text:sub(1, 1) == ':', text:sub(-1) == ':'
    align[i] = left and (right and 'center' or 'left') or right and 'right' or false
  end
  rule.separator, rule.irregular = true, not strict or nil
  return rule, align
end

function M.lenient(header, src)
  if not M.piped(header.text) or not M.piped(src.text) then return end
  local head, width = M.row(header)
  local _, count = M.row(src)
  if width > count then
    local narrow, cells = M.row(header, count, true)
    if cells == count then
      local rows, align = M.table(header, src, narrow)
      if rows then return rows, align end
      head, width = narrow, cells
    end
  end
  if width < 2 then return end
  local rule, align = M.separator(src, width)
  if rule then return { head, rule }, align end
  local row, cells = M.row(src, width, true)
  if cells ~= width then return end
  align = {}
  for i = 1, width do align[i] = false end
  return { head, row }, align
end

return M
