local M = {}
local path = vim.api.nvim_get_runtime_file('lua/straps-render/inline/characters.json', false)[1]
local data = vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
local entities, folds, punctuation = data.entities, data.folds, {}
for _, value in ipairs(data.punctuation) do punctuation[value] = true end

function M.fold(s)
  return (s:gsub('[A-Z\194-\244][\128-\191]*', folds))
end

function M.entity(s, i)
  local candidate = s:sub(i, i + 33)
  local name, after = candidate:match('^&(%a%w*);()')
  if name and entities[name] then return entities[name], i + after - 1 end
  local digits, finish = candidate:match('^&#(%d+);()')
  local base = 10
  if not digits then
    digits, finish = candidate:match('^&#[xX](%x+);()')
    base = 16
  end
  if not digits or #digits > (base == 10 and 7 or 6) then return end
  local n = tonumber(digits, base)
  if n == 0 or n > 0x10ffff or n >= 0xd800 and n <= 0xdfff then n = 0xfffd end
  return vim.fn.nr2char(n), i + finish - 1
end

function M.decode(s)
  local parts, i = {}, 1
  while i <= #s do
    local j = s:find('[&\\]', i) or #s + 1
    parts[#parts + 1] = s:sub(i, j - 1)
    local literal, after = M.entity(s, j)
    if s:match('^\\%p', j) then literal, after = s:sub(j + 1, j + 1), j + 2 end
    parts[#parts + 1], i = literal or s:sub(j, j), after or j + 1
  end
  return table.concat(parts)
end

local function classify(s, i)
  local byte = s:byte(i)
  if not byte then return true, false end
  if byte < 128 then return s:find('^[ \t\r\n\f]', i) ~= nil, s:find('^%p', i) ~= nil end
  while i > 1 and byte >= 128 and byte < 192 do i = i - 1; byte = s:byte(i) end
  local c = s:match('^.[\128-\191]*', i)
  local n = vim.fn.char2nr(c)
  local space = n == 160 or n == 5760 or n >= 8192 and n <= 8202 or n == 8239 or n == 8287 or n == 12288
  return space, punctuation[n] == true
end

function M.flanking(s, start, after, marker)
  local before_space, before_punct = classify(s, start - 1)
  local after_space, after_punct = classify(s, after)
  local left = not after_space and (not after_punct or before_space or before_punct)
  local right = not before_space and (not before_punct or after_space or after_punct)
  if marker == '_' then return left and (not right or before_punct), right and (not left or after_punct) end
  return left, right
end

return M
