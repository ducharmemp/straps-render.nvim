local api = vim.api

local function preceding(buf, state, changed, boundary, draft)
  if draft and changed > draft then return draft end
  local stop = math.min(changed, boundary)
  while stop > 0 do
    local first = math.max(0, stop - 64)
    local lines = api.nvim_buf_get_lines(buf, first, stop, false)
    for i = #lines, 1, -1 do
      if lines[i]:sub(1, 10) == '%%[straps:' and state.match_marker(lines[i]) then return first + i - 1 end
    end
    stop = first
  end
  return 0
end

return function(buf, changed)
  local state = require('straps.state')
  local boundary, draft = state.transcript_end(buf), state.draft_row(buf)
  local offset = changed and preceding(buf, state, changed, boundary, draft) or 0
  local lines = api.nvim_buf_get_lines(buf, offset, -1, false)
  boundary = boundary - offset
  local blocks, first, kind, attrs, marker = {}, 1, 'preamble'
  local function emit(start, last, col, text)
    if last < start then return end
    blocks[#blocks + 1] = {
      kind = kind, attrs = attrs, marker = marker, inline = text ~= nil,
      lines = text and { text } or vim.list_slice(lines, start, last),
      range = { offset + start - 1, col, offset + last - 1, #lines[last] },
    }
  end
  for i = 1, boundary do
    local line = lines[i]
    if line:sub(1, 10) == '%%[straps:' then
      local role, data, text = state.match_marker(line)
      if role then
        emit(first, i - 1, 0)
        first, kind, attrs, marker = i + 1, role, data, offset + i - 1
        if text then emit(i, i, #line - #text, text) end
      end
    end
  end
  emit(first, boundary, 0)
  kind, attrs, marker = 'draft', nil, draft
  emit(boundary + (marker and 2 or 1), #lines, 0)
  return blocks, offset
end
