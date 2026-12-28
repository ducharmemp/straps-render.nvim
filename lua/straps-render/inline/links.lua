local chars = require('straps-render.inline.characters')
local M = {}

local function label(s, i)
  if s:sub(i, i) ~= '[' then return end
  local j = i + 1
  while j <= #s and j - i <= 3997 do
    local c = s:sub(j, j)
    if c == '[' then return end
    if c == ']' then
      local raw = s:sub(i + 1, j - 1)
      if vim.fn.strchars(raw) > 999 then return end
      return chars.fold(raw:gsub('[ \t\n\r]+', ' '):gsub('^ ', ''):gsub(' $', '')), j + 1
    end
    j = j + (s:match('^\\%p', j) and 2 or 1)
  end
end

local function destination(s, i)
  local angle = s:sub(i, i) == '<'
  local j, depth = i + (angle and 1 or 0), 0
  while j <= #s do
    local c = s:sub(j, j)
    if angle then
      if c == '>' then return chars.decode(s:sub(i + 1, j - 1)), j + 1 end
      if c == '<' or c == '\n' then return end
    elseif c:match('[%c ]') or c == ')' and depth == 0 then
      break
    elseif c == '(' then depth = depth + 1
    elseif c == ')' then depth = depth - 1 end
    j = j + (s:match('^\\%p', j) and 2 or 1)
  end
  if not angle and depth == 0 and j > i then return chars.decode(s:sub(i, j - 1)), j end
end

local function title(s, i)
  local open = s:match('^["\'(]', i)
  if not open then return end
  local close, j = open == '(' and ')' or open, i + 1
  while j <= #s do
    local c = s:sub(j, j)
    if c == close then return chars.decode(s:sub(i + 1, j - 1)), j + 1 end
    if c == open or c == '\n' and s:match('^\n[ \t]*\n', j) then return end
    j = j + (s:match('^\\%p', j) and 2 or 1)
  end
end

local function space(s, i) return s:match('^[ \t]*\n?[ \t]*()', i) end

local function line_end(s, i)
  return s:match('^[ \t]*()\n', i) or s:match('^[ \t]*$', i) and #s
end

function M.definition(s)
  local name, i = label(s, s:match('^ ? ? ?()'))
  if not name or name == '' or s:sub(i, i) ~= ':' then return end
  local url, j = destination(s, space(s, i + 1))
  if not url then return end
  local k = space(s, j)
  if k > j then
    local t, after = title(s, k)
    local finish = t and line_end(s, after)
    if finish then return name, url, t, finish end
  end
  local finish = line_end(s, j)
  if finish then return name, url, nil, finish end
end

local function direct(s, i)
  i = space(s, i + 1)
  if s:sub(i, i) == ')' then return '', nil, i + 1 end
  local url, j = destination(s, i)
  if not url then return end
  local k = space(s, j)
  if s:sub(k, k) == ')' then return url, nil, k + 1 end
  if k == j then return end
  local t, after = title(s, k)
  if not t then return end
  k = space(s, after)
  if s:sub(k, k) == ')' then return url, t, k + 1 end
end

function M.resolve(s, start, i, refs)
  if s:sub(i, i) == '(' then
    local url, t, after = direct(s, i)
    if url then return url, t, after end
  end
  if not next(refs) then return end
  local name, after = label(s, i)
  if not name or s:sub(i, i + 1) == '[]' then
    local short, stop = label(s, start)
    if stop ~= i then return end
    name, after = short, after or i
  end
  local ref = refs[name]
  if ref then return ref.destination, ref.title, after end
end

return M
