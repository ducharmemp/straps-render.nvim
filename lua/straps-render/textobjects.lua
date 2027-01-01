local api = vim.api
local blocks = require('straps-render.blocks')
local markdown = require('straps-render.markdown')
local parse = require('straps-render.parse')
local sections = require('straps-render.sections')
local M = {}

local function target(around)
  local buf, row = api.nvim_get_current_buf(), api.nvim_win_get_cursor(0)[1] - 1
  for _, block in ipairs(sections.parts(buf, markdown.messages(blocks(buf, row)), markdown.matches)) do
    if markdown.matches(block) and block.range[1] <= row and row <= block.range[3] then
      for _, element in ipairs(parse(block, {})) do
        local first, last = element.range[1], element.range[3]
        if element.kind == 'code' and not element.indented and not element.unclosed and first ~= block.marker
            and first <= row and row <= last then
          if around then return first + 1, last + 1 end
          if #element.lines > 0 then return first + 2, last end
        end
      end
    end
  end
end

function M.select(around)
  local first, last = target(around)
  if not first then error('straps-render: no code block under the cursor', 0) end
  if vim.fn.mode():find('[vV\22]') then vim.cmd('normal! \27') end
  api.nvim_win_set_cursor(0, { first, 0 })
  vim.cmd('normal! V')
  api.nvim_win_set_cursor(0, { last, 0 })
end

function M.install(buf)
  local maps = {}
  for lhs, around in pairs({ iC = false, aC = true }) do
    for _, mode in ipairs({ 'x', 'o' }) do
      local taken = vim.iter(api.nvim_buf_get_keymap(buf, mode)):any(function(map) return map.lhs == lhs end)
      if not taken then
        local function callback()
          return target(around) and ('<Cmd>lua require("straps-render.textobjects").select(%s)<CR>'):format(around) or lhs
        end
        vim.keymap.set(mode, lhs, callback, { buffer = buf, expr = true,
          desc = 'straps-render: ' .. (around and 'code block with fences' or 'code block body') })
        maps[#maps + 1] = { mode = mode, lhs = lhs, callback = callback }
      end
    end
  end
  return maps
end

function M.remove(buf, maps)
  for _, own in ipairs(maps or {}) do
    for _, map in ipairs(api.nvim_buf_get_keymap(buf, own.mode)) do
      if map.lhs == own.lhs and map.callback == own.callback then vim.keymap.del(own.mode, own.lhs, { buffer = buf }) end
    end
  end
end

return M
