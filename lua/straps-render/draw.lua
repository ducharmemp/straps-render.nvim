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

function M.table(element)
  local marks, widths, sizes, first = {}, {}, {}, 0
  local function pad(row, col, size)
    if size > 0 then
      marks[#marks + 1] = { row, col, { virt_text = { { (' '):rep(size) } }, virt_text_pos = 'inline' } }
    end
  end
  for i, row in ipairs(element.rows) do
    sizes[i] = {}
    for _, pipe in ipairs(row.pipes) do highlight(marks, { row.row, pipe, row.row, pipe + 1 }, 'StrapsRenderTable') end
    first = math.max(first, row.cells[1].range[2] - (i == 1 and element.range[2] or 0))
    for j, cell in ipairs(row.cells) do
      styled(marks, cell.spans)
      sizes[i][j] = vim.fn.strdisplaywidth(cell.text)
      widths[j] = math.max(widths[j] or 0, sizes[i][j])
    end
  end
  for i, row in ipairs(element.rows) do
    local base = i == 1 and element.range[2] or 0
    pad(row.row, row.cells[1].range[2], first + base - row.cells[1].range[2])
    for j, cell in ipairs(row.cells) do
      local extra = widths[j] - sizes[i][j]
      local alignment = element.align and element.align[j]
      local left = alignment == 'right' and extra or alignment == 'center' and math.floor(extra / 2) or 0
      pad(row.row, cell.range[2], left)
      pad(row.row, cell.range[4], extra - left)
    end
  end
  return marks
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
