local M = {}

local function highlight(marks, range, group)
  marks[#marks + 1] = { range[1], range[2], { end_row = range[3], end_col = range[4], hl_group = group } }
end

local function styled(marks, spans)
  for _, span in ipairs(spans) do
    marks[#marks + 1] = { span.row, span.start, { end_col = span.inner_start, conceal = '' } }
    highlight(marks, { span.row, span.inner_start, span.row, span.inner_stop }, 'StrapsRender' .. span.style)
    marks[#marks + 1] = { span.row, span.inner_stop, { end_col = span.stop, conceal = '' } }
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
  local marks, widths, sizes = {}, {}, {}
  for i, row in ipairs(element.rows) do
    sizes[i] = {}
    for j, pipe in ipairs(row.pipes) do
      highlight(marks, { row.row, pipe, row.row, pipe + 1 }, 'StrapsRenderTable')
      local cell = row.cells[j - 1]
      if cell then
        styled(marks, cell.spans)
        sizes[i][j] = vim.fn.strdisplaywidth(cell.text)
        widths[j] = math.max(widths[j] or 0, sizes[i][j])
      end
    end
  end
  for i, row in ipairs(element.rows) do
    for j = 2, #row.pipes do
      local pad = widths[j] - sizes[i][j]
      if pad > 0 then
        marks[#marks + 1] = { row.row, row.pipes[j], { virt_text = { { (' '):rep(pad) } }, virt_text_pos = 'inline' } }
      end
    end
  end
  return marks
end

local function captures(marks, source, lang, row)
  lang = vim.treesitter.language.get_lang(lang) or lang
  local query = vim.treesitter.query.get(lang, 'highlights')
  if not query then return end
  local parser = vim.treesitter.get_string_parser(source, lang)
  local root = parser:parse()[1]:root()
  for id, node in query:iter_captures(root, source) do
    local name = query.captures[id]
    if name:sub(1, 1) ~= '_' then
      local a, b, c, d = node:range()
      highlight(marks, { row + a, b, row + c, d }, '@' .. name .. '.' .. lang)
    end
  end
end

function M.code(element)
  local marks = {}
  highlight(marks, element.range, 'StrapsRenderCode')
  if element.lang and #element.lines > 0 then
    pcall(captures, marks, table.concat(element.lines, '\n'), element.lang, element.range[1] + 1)
  end
  return marks
end

return M
