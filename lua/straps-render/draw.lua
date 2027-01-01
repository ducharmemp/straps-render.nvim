local layout = require('straps-render.table')
local M = {}

local function highlight(marks, range, group)
  marks[#marks + 1] = { range[1], range[2], { end_row = range[3], end_col = range[4], hl_group = group } }
end

local function styled(marks, spans)
  for _, span in ipairs(spans) do
    local function hide(a, b, replacement)
      if a >= b then return end
      local opts = { end_col = b, conceal = replacement or '' }
      marks[#marks + 1] = { span.row, a, opts }
    end
    if span.replacement then
      hide(span.start, span.stop, span.replacement)
    else
      hide(span.start, span.inner_start)
      if span.inner_start < span.inner_stop then
        highlight(marks, { span.row, span.inner_start, span.row, span.inner_stop }, 'StrapsRender' .. span.style)
      end
      hide(span.inner_stop, span.stop)
    end
  end
  return marks
end

function M.text(element)
  return styled({}, element.spans)
end

function M.heading(element)
  local marks = {}
  highlight(marks, element.range, 'StrapsRenderHeading')
  return styled(marks, element.spans)
end

local function pipes(element)
  local marks = {}
  for _, row in ipairs(element.rows) do
    for _, pipe in ipairs(row.pipes) do highlight(marks, { row.row, pipe, row.row, pipe + 1 }, 'StrapsRenderTable') end
  end
  return marks
end

local function trim(marks, row)
  local _, closed = layout.edges(row)
  local stop = row.cells[#row.cells].range[4] + (closed and 1 or 0)
  if row.suffix == 0 and stop < row.range[4] then marks[#marks + 1] = { row.row, stop, { end_col = row.range[4], conceal = '' } } end
end

local function unpadded(element)
  local marks = pipes(element)
  for _, row in ipairs(element.rows) do
    for _, cell in ipairs(row.cells) do styled(marks, cell.spans) end
  end
  return marks
end

local function separator(element, row, sizes)
  local left, right = layout.edges(element.rows[1])
  local line = left and {} or { { ' ' } }
  for j, size in ipairs(sizes) do
    if j > 1 then line[#line + 1] = { '|', 'StrapsRenderTable' } end
    line[#line + 1] = { layout.rule(size), 'StrapsRenderTable' }
  end
  if right then line[#line + 1] = { '|', 'StrapsRenderTable' } end
  return { row.row, row.cells[1].range[2], { end_col = row.range[4], conceal = '', virt_text = line, virt_text_pos = 'inline' } }
end

local function padded(element, sizes, widths)
  local marks, first = unpadded(element), 0
  local function put(row, col, text, position, group)
    if text == '' then return end
    marks[#marks + 1] = { row, col, { virt_text = { { text, group } }, virt_text_pos = position, hl_mode = group and 'combine' or nil } }
  end
  for i, row in ipairs(element.rows) do first = math.max(first, row.cells[1].range[2] - (i == 1 and element.range[2] or 0)) end
  for i, row in ipairs(element.rows) do
    local base = i == 1 and element.range[2] or 0
    put(row.row, row.range[2], (' '):rep(first + base - row.cells[1].range[2]), 'inline')
    if row.irregular then
      if element.wrap then marks[#marks + 1] = separator(element, row, widths) end
    else
      trim(marks, row)
    end
    for j, cell in ipairs(row.irregular and {} or row.cells) do
      local extra = widths[j] - sizes[i][j]
      if row.separator then
        local from, to = cell.text:find('%-+')
        local col = cell.range[2]
        put(row.row, col + from - 1, layout.rule(to - from + 1), 'overlay', 'StrapsRenderTable')
        put(row.row, col + to, layout.rule(extra), 'inline', 'StrapsRenderTable')
      else
        local alignment = element.align and element.align[j]
        local left = alignment == 'right' and extra or alignment == 'center' and math.floor(extra / 2) or 0
        put(row.row, cell.range[2], (' '):rep(left), 'inline')
        put(row.row, cell.range[4], (' '):rep(extra - left), 'inline')
      end
    end
  end
  return marks
end

local function wrapped(element, widths, frame)
  local marks = pipes(element)
  for _, row in ipairs(element.rows) do
    local cells, lines = row.cells, layout.lines(element, row, widths, frame)
    if not row.irregular then trim(marks, row) end
    if row.prefix < frame.margin then
      marks[#marks + 1] = { row.row, row.range[2], { virt_text = { { (' '):rep(frame.margin - row.prefix) } }, virt_text_pos = 'inline' } }
    end
    if row.irregular then
      marks[#marks + 1] = separator(element, row, vim.tbl_map(function(size) return size + 2 end, widths))
    else
      marks[#marks + 1] = { row.row, cells[1].range[2], { end_col = cells[#cells].range[4], conceal = '',
        virt_text = lines[1], virt_text_pos = 'inline' } }
    end
    table.remove(lines, 1)
    if #lines > 0 then marks[#marks + 1] = { row.row, row.range[2], { virt_lines = lines } } end
  end
  return marks
end

function M.table(element)
  local sizes, widths, total = {}, {}, 0
  for i, row in ipairs(element.rows) do
    sizes[i] = {}
    for j, cell in ipairs(row.cells) do
      sizes[i][j] = row.irregular and 0 or vim.fn.strdisplaywidth(cell.text)
      widths[j] = math.max(widths[j] or 0, sizes[i][j])
    end
  end
  for _, size in ipairs(widths) do total = total + size end
  if not element.width then return padded(element, sizes, widths) end
  for _, label in ipairs({ element.rows[1].label or 0, 0 }) do
    local frame = layout.frame(element, label)
    if frame.size + total <= element.width then return padded(element, sizes, widths) end
    local columns = element.wrap and layout.columns(element, frame)
    if columns then return wrapped(element, columns, frame) end
  end
  return unpadded(element)
end

local function captures(marks, source, lang, row, element)
  lang = vim.treesitter.language.get_lang(lang) or lang
  local query = vim.treesitter.query.get(lang, 'highlights')
  if not query then return end
  local parser = vim.treesitter.get_string_parser(source, lang)
  local root = parser:parse()[1]:root()
  for id, node in query:iter_captures(root, source) do
    local name = query.captures[id]
    if name:sub(1, 1) ~= '_' then
      local a, b, c, d = node:range()
      for i = a, math.min(c, #element.lines - 1) do
        local shift = element.columns and element.columns[i + 1] or 0
        local first, last = i == a and b or 0, i == c and d or #element.lines[i + 1]
        if first < last then highlight(marks, { row + i, shift + first, row + i, shift + last }, '@' .. name .. '.' .. lang) end
      end
    end
  end
end

function M.code(element)
  local marks = {}
  highlight(marks, element.range, 'StrapsRenderCode')
  if element.lang and #element.lines > 0 then
    pcall(captures, marks, table.concat(element.lines, '\n'), element.lang, element.range[1] + 1, element)
  end
  return marks
end

return M
