local api = vim.api
local M = {}
local drawable = vim.fn.has('nvim-0.13') == 1
local kinds = { n = 'n', c = 'c', i = 'i', R = 'i', v = 'v', V = 'v', ['\22'] = 'v', s = 'v', S = 'v', ['\19'] = 'v' }

function M.measure(buf, previous)
  local width, wrap = nil, drawable
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local info = vim.fn.getwininfo(win)[1]
    local size = math.max(1, info.width - info.textoff)
    width, wrap = math.min(width or size, size), wrap and vim.wo[win].conceallevel > 1
  end
  if not width then return previous end
  return { width = width, wrap = wrap }
end

local function shown(buf)
  if api.nvim_get_current_buf() ~= buf then return end
  local kind = kinds[api.nvim_get_mode().mode:sub(1, 1)]
  if not kind then return end
  local cursor = vim.fn.line('.') - 1
  local first, last = cursor, cursor
  local wins = { api.nvim_get_current_win() }
  if kind == 'v' then
    local anchor = vim.fn.line('v') - 1
    first, last, wins = math.min(cursor, anchor), math.max(cursor, anchor), vim.fn.win_findbuf(buf)
  end
  for _, win in ipairs(wins) do
    if not vim.wo[win].concealcursor:find(kind, 1, true) then return first, last end
  end
end

function M.revealed(buf)
  local first, last = shown(buf)
  return function(from, to) return first ~= nil and from <= last and to >= first end
end

return M
