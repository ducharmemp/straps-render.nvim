local visible = require('straps-render.visible')
local width = vim.fn.strdisplaywidth
local M = {}

local function wrap(text, limit)
  local lines, first, last, size = {}, nil, nil, 0
  local function finish()
    lines[#lines + 1] = { first, last, size }
    first, size = nil, 0
  end
  for start, word, stop in text:gmatch('()(%S+)()') do
    local total, gap = width(word), first and start - 1 - last or 0
    if first and size + gap + total > limit then
      finish()
      gap = 0
    end
    if total <= limit then
      first, last, size = first or start - 1, stop - 1, size + gap + total
    else
      local pos = start - 1
      for _, character in ipairs(vim.fn.split(word, '\\zs')) do
        local cells = width(character)
        if first and size + cells > limit then finish() end
        first, last, size = first or pos, pos + #character, size + cells
        pos = pos + #character
      end
    end
  end
  if first or #lines == 0 then
    first, last = first or 0, last or 0
    finish()
  end
  return lines
end

local function chunks(text, line, styles)
  local edges, result = { line[1], line[2] }, {}
  for _, style in ipairs(styles) do
    for i = 1, 2 do
      if style[i] > line[1] and style[i] < line[2] then edges[#edges + 1] = style[i] end
    end
  end
  table.sort(edges)
  for i = 2, #edges do
    local first, last, groups = edges[i - 1], edges[i], {}
    if first < last then
      for _, style in ipairs(styles) do
        if style[1] <= first and style[2] >= last then groups[#groups + 1] = style[3] end
      end
      result[#result + 1] = { text:sub(first + 1, last), groups }
    end
  end
  return result
end

function M.rule(cells)
  return (width('─') == 1 and '─' or '-'):rep(cells)
end

function M.edges(row)
  local cells, pipes = row.cells, row.pipes
  local left = pipes[1] ~= nil and pipes[1] < cells[1].range[2]
  local right = pipes[#pipes] ~= nil and pipes[#pipes] >= cells[#cells].range[4]
  return left, right
end

function M.frame(element, label)
  local left, right = M.edges(element.rows[1])
  local outer, margin = 0, 0
  for i, row in ipairs(element.rows) do
    outer, margin = math.max(outer, (i == 1 and label or 0) + (row.irregular and 0 or row.suffix)), math.max(margin, row.prefix)
  end
  return { size = outer + margin + (left and 1 or 0) + (right and 1 or 0) + #element.rows[1].cells - 1, margin = margin,
    left = left, right = right }
end

function M.columns(element, frame)
  local widths, total = {}, frame.size
  for _, row in ipairs(element.rows) do
    if not row.separator then
      for j, cell in ipairs(row.cells) do widths[j] = math.max(widths[j] or 1, width((vim.trim(cell.text):gsub('\t', ' ')))) end
    end
  end
  for _, size in ipairs(widths) do total = total + size + 2 end
  while total > element.width do
    local widest = 1
    for j, size in ipairs(widths) do
      if size > widths[widest] then widest = j end
    end
    if widths[widest] <= 3 then return end
    widths[widest], total = widths[widest] - 1, total - 1
  end
  return widths
end

local function fill(content, size, alignment)
  local extra = math.max(0, size - content.size)
  local left = alignment == 'right' and extra or alignment == 'center' and math.floor(extra / 2) or 0
  local result = { { (' '):rep(left + 1) } }
  vim.list_extend(result, content)
  result[#result + 1] = { (' '):rep(extra - left + 1) }
  return result
end

local function contents(cell, limit)
  local text, styles, lines = cell.text:gsub('\t', ' '), visible.styles(cell), {}
  for i, line in ipairs(wrap(text, limit)) do
    lines[i] = chunks(text, line, styles)
    lines[i].size = line[3]
  end
  return lines
end

function M.lines(element, row, widths, frame)
  local cells, height, result = {}, 1, {}
  for j, cell in ipairs(row.cells) do
    cells[j] = row.separator and { { { M.rule(widths[j]), 'StrapsRenderTable' }, size = widths[j] } } or contents(cell, widths[j])
    height = math.max(height, #cells[j])
  end
  local left, closed = M.edges(row)
  for h = 1, height do
    local line = {}
    if h > 1 then
      line[1] = { (' '):rep((row.label or 0) + frame.margin) }
      if frame.left then line[2] = left and { '|', 'StrapsRenderTable' } or { ' ' } end
    elseif frame.left and not left then
      line[1] = { ' ' }
    end
    for j, size in ipairs(widths) do
      if j > 1 then line[#line + 1] = { '|', 'StrapsRenderTable' } end
      vim.list_extend(line, fill(cells[j][h] or { size = 0 }, size, element.align and element.align[j]))
    end
    if frame.right and (h > 1 or not closed) then line[#line + 1] = { '|', 'StrapsRenderTable' } end
    result[h] = line
  end
  return result
end

return M
