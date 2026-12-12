local api = vim.api

return function(buf)
  local state = require('straps.state')
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local boundary = state.transcript_end(buf)
  local blocks, first, kind, attrs, marker = {}, 1, 'preamble'
  local function emit(start, last, col, text)
    if last < start then return end
    blocks[#blocks + 1] = {
      kind = kind, attrs = attrs, marker = marker, inline = text ~= nil,
      lines = text and { text } or vim.list_slice(lines, start, last),
      range = { start - 1, col, last - 1, #lines[last] },
    }
  end
  for i = 1, boundary do
    local line = lines[i]
    if line:sub(1, 10) == '%%[straps:' then
      local role, data, text = state.match_marker(line)
      if role then
        emit(first, i - 1, 0)
        first, kind, attrs, marker = i + 1, role, data, i - 1
        if text then emit(i, i, #line - #text, text) end
      end
    end
  end
  emit(first, boundary, 0)
  kind, attrs, marker = 'draft', nil, state.draft_row(buf)
  emit(boundary + (marker and 2 or 1), #lines, 0)
  return blocks
end
