local document = require('straps-render.document')
local visible = require('straps-render.visible').text
local styles = { strong = 'Bold', emph = 'Italic', strike = 'Strike', code = 'Code', link = 'Link', image = 'Image',
  html = 'Html', linebreak = 'Break' }

local function project(node, origin, offset)
  local rows, ends, length = {}, {}, 0
  for i, part in ipairs(node.source) do
    rows[i] = {}
    ends[i] = length + #part.text
    length = ends[i] + 1
  end
  local function visit(nodes, first)
    for _, n in ipairs(nodes) do
      while ends[first] and ends[first] <= n.start do first = first + 1 end
      local style = styles[n.kind]
      for i = first, #ends do
        local part = node.source[i]
        local from = ends[i] - #part.text
        if from >= n.stop then break end
        local col = offset(part.line) + part.col
        local function at(p) return col + math.max(0, math.min(#part.text, p - from)) end
        local a, b = at(n.start), at(n.stop)
        local replacement
        if (n.kind == 'text' or n.kind == 'code') and n.literal and n.start >= from and n.stop <= ends[i] then
          local left, right = at(n.inner_start or n.start), at(n.inner_stop or n.stop)
          if part.text:sub(left - col + 1, right - col) ~= n.literal and not n.literal:find('%c') and vim.fn.strchars(n.literal) == 1 then
            replacement = n.literal
          end
        end
        if b > a and (style or replacement) then
          local spans = rows[i]
          spans[#spans + 1] = { style = style, row = origin + part.line, start = a, stop = b,
            inner_start = at(n.inner_start or n.start), inner_stop = at(n.inner_stop or n.stop),
            destination = n.destination, title = n.title, replacement = replacement }
        end
      end
      if n.children then visit(n.children, first) end
    end
  end
  visit(node.spans, 1)
  return rows
end

return function(block, options, restart_data)
  local lines, origin, elements = block.lines, block.range[1] - 1, {}
  local function offset(i) return i == 1 and block.range[2] or 0 end
  local function range(first, last, col)
    return { origin + first, offset(first) + (col or 0), origin + last, offset(last) + #lines[last] }
  end
  local function add(element) elements[#elements + 1] = element end
  local function marker(i, start, stop, style)
    local row, a, b = origin + i, offset(i) + start, offset(i) + stop
    add({ kind = 'text', range = { row, a, row, b }, spans = {
      { row = row, start = a, stop = b, inner_start = a, inner_stop = b, style = style } } })
  end
  local function grid(node)
    local rows, aligned = {}, false
    for _, alignment in ipairs(node.align) do if alignment then aligned = true end end
    for i, row in ipairs(node.rows) do
      local line, cells, pipes = row.line, {}, {}
      local base, r = offset(line), origin + line
      local start = math.min(row.pipes[1] or row[1].start, row[1].start)
      for j, col in ipairs(row.pipes) do pipes[j] = base + col end
      for j, cell in ipairs(row) do
        local a, b = cell.start or #lines[line], cell.stop or #lines[line]
        local spans = cell.spans and project(cell, origin, offset)[1] or {}
        local text = visible(lines[line]:sub(a + 1, b), base + a, spans)
        cells[j] = { range = { r, base + a, r, base + b }, text = text, spans = spans }
      end
      local stop = row[#row].stop or #lines[line]
      if lines[line]:sub(stop + 1, stop + 1) == '|' then stop = stop + 1 end
      local suffix = lines[line]:sub(stop + 1):gsub('^[ \t]+$', ''):gsub('\t', (' '):rep(8))
      rows[i] = { row = r, range = { r, base + start, r, base + #lines[line] }, prefix = vim.fn.strdisplaywidth(lines[line]:sub(1, start)),
        suffix = vim.fn.strdisplaywidth(suffix), pipes = pipes, separator = row.separator or false, irregular = row.irregular,
          cells = cells }
    end
    add({ kind = 'table', range = range(node.first, node.last), rows = rows, align = aligned and node.align or nil })
  end
  local function visit(nodes)
    for _, node in ipairs(nodes) do
      local kind, first, last = node.kind, node.first, node.last
      if kind == 'code' then
        local body, columns, shifted = {}, {}, false
        for i, part in ipairs(node.source) do
          body[i], columns[i] = part.text, part.col
          if part.col ~= 0 then shifted = true end
        end
        add({ kind = 'code', range = range(first, last, node.col), lines = body, lang = (node.info or ''):match('^%s*([%w_+-]+)'),
          columns = shifted and columns or nil, indented = not node.fenced or nil, unclosed = node.fenced and not node.closed or nil })
      elseif kind == 'table' and options.tables then
        grid(node)
      elseif kind == 'heading' or kind == 'paragraph' then
        local heading = kind == 'heading' and options.headings
        local rows, text, spans = project(node, origin, offset), {}, {}
        for j, part in ipairs(node.source) do
          local i = part.line
          local shown = visible(lines[i], offset(i), rows[j])
          if heading then
            text[j] = shown
            vim.list_extend(spans, rows[j])
          else
            add({ kind = 'text', range = range(i, i), text = shown, spans = rows[j] })
          end
        end
        if heading then
          add({ kind = 'heading', level = node.level, range = range(first, last), text = table.concat(text, '\n'), spans = spans })
        end
      elseif kind == 'table' then
        for i = first, last do add({ kind = 'text', range = range(i, i), text = lines[i], spans = {} }) end
      elseif kind == 'html' or kind == 'rule' then
        for i = first, last do marker(i, 0, #lines[i], kind == 'html' and 'Html' or 'Rule') end
      elseif kind == 'item' then
        marker(first, node.col, node.task_col or node.marker_stop, 'List')
        if node.task_col then marker(first, node.task_col, node.marker_stop, node.checked and 'Checked' or 'Task') end
      elseif kind == 'quote' then
        for _, m in ipairs(node.markers) do marker(m.line, m.col, m.marker_stop, 'Quote') end
      end
      if node.children then visit(node.children) end
    end
  end
  visit(document(lines, true, restart_data, options.tables))
  return elements
end
