local M = {}

local function edits(base, spans)
  local found = {}
  for _, span in ipairs(spans) do
    if span.replacement then
      found[#found + 1] = { span.start - base, span.stop - base, span.replacement }
    else
      if span.start < span.inner_start then found[#found + 1] = { span.start - base, span.inner_start - base, '' } end
      if span.inner_stop < span.stop then found[#found + 1] = { span.inner_stop - base, span.stop - base, '' } end
    end
  end
  table.sort(found, function(a, b) return a[1] < b[1] end)
  local applied, pos = {}, 0
  for _, edit in ipairs(found) do
    if edit[1] >= pos and edit[2] > edit[1] then applied[#applied + 1], pos = edit, edit[2] end
  end
  return applied
end

function M.text(text, base, spans)
  local parts, pos = {}, 0
  for _, edit in ipairs(edits(base, spans)) do
    parts[#parts + 1] = text:sub(pos + 1, edit[1]) .. edit[3]
    pos = edit[2]
  end
  return table.concat(parts) .. text:sub(pos + 1)
end

function M.styles(cell)
  local base = cell.range[2]
  local applied, styles = edits(base, cell.spans), {}
  local function offset(col)
    local hidden = 0
    for _, edit in ipairs(applied) do
      if col < edit[2] then return math.min(col, edit[1]) - hidden end
      hidden = hidden + edit[2] - edit[1] - #edit[3]
    end
    return col - hidden
  end
  for _, span in ipairs(cell.spans) do
    if span.style then
      local first, last = offset(span.inner_start - base), offset(span.inner_stop - base)
      if first < last then styles[#styles + 1] = { first, last, 'StrapsRender' .. span.style } end
    end
  end
  return styles
end

return M
