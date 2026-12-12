local M = {}
local prose = { preamble = true, user = true, system = true, assistant = true, draft = true }
local styles = { ['**'] = 'Bold', __ = 'Bold', ['*'] = 'Italic', _ = 'Italic', ['~~'] = 'Strike', ['`'] = 'Code' }

function M.matches(block)
  return prose[block.kind] == true
end

local function inline(ctx, row, base, text)
  local visible, start, pos = {}, 1, 1
  while true do
    local a = text:find('[*_~`]', pos)
    if not a then break end
    local char = text:sub(a, a)
    local _, b = text:find('%' .. char .. '+', a)
    local token = text:sub(a, b)
    pos = b + 1
    local before = text:sub(a - 1, a - 1)
    if styles[token] and (a == 1 or before:match("[%s%[({'\"]")) then
      local close = text:find(token, pos, true)
      if close and close > pos then
        local after = close + #token
        local body = text:sub(pos, close - 1)
        local boundary = after > #text or text:sub(after, after):match("[%s%])}'\".,:;!?]")
        if boundary and not body:find('^%s') and not body:find('%s$')
            and (char == '`' or not body:find('[\\`*]')) then
          ctx:mark(row, base + a - 1, { end_col = base + b, conceal = '' })
          ctx:highlight({ row, base + b, row, base + close - 1 }, 'StrapsRender' .. styles[token])
          ctx:mark(row, base + close - 1, { end_col = base + after - 1, conceal = '' })
          visible[#visible + 1] = text:sub(start, a - 1) .. body
          start, pos = after, after
        end
      end
    end
  end
  return table.concat(visible) .. text:sub(start)
end

local function pipes(line)
  if not line or not line:match('^ *|.*| *$') or line:find('\\|') or line:find('\t') then return end
  local cols = {}
  for p in line:gmatch('()|') do cols[#cols + 1] = p end
  return cols
end

local function render_table(ctx, lines, first, origin)
  local header = pipes(lines[first])
  local sep = header and pipes(lines[first + 1])
  if not sep or #sep ~= #header or sep[1] ~= header[1] then return end
  for j = 2, #sep do
    local cell = vim.trim(lines[first + 1]:sub(sep[j - 1] + 1, sep[j] - 1))
    if not cell:match('^:?%-+:?$') then return end
  end
  local widths, rows = {}, {}
  for i = first, #lines do
    local cols = pipes(lines[i])
    if not cols or #cols ~= #header or cols[1] ~= header[1] then break end
    local row = origin + i
    local sizes = {}
    rows[#rows + 1] = { row = row, cols = cols, sizes = sizes }
    for j, p in ipairs(cols) do
      ctx:highlight({ row, p - 1, row, p }, 'StrapsRenderTable')
      if j > 1 then
        local left = cols[j - 1]
        local cell = lines[i]:sub(left + 1, p - 1)
        sizes[j] = vim.fn.strdisplaywidth(inline(ctx, row, left, cell))
        widths[j] = math.max(widths[j] or 0, sizes[j])
      end
    end
  end
  for _, r in ipairs(rows) do
    for j = 2, #r.cols do
      local pad = widths[j] - r.sizes[j]
      if pad > 0 then
        ctx:mark(r.row, r.cols[j] - 1, { virt_text = { { (' '):rep(pad) } }, virt_text_pos = 'inline' })
      end
    end
  end
  return first + #rows
end

local function captures(ctx, source, lang, row)
  lang = vim.treesitter.language.get_lang(lang) or lang
  local query = vim.treesitter.query.get(lang, 'highlights')
  if not query then return end
  local parser = vim.treesitter.get_string_parser(source, lang)
  local root = parser:parse()[1]:root()
  for id, node in query:iter_captures(root, source) do
    local name = query.captures[id]
    if name:sub(1, 1) ~= '_' then
      local a, b, c, d = node:range()
      ctx:highlight({ row + a, b, row + c, d }, '@' .. name .. '.' .. lang)
    end
  end
end

local function fence(ctx, lines, first, origin, base, run)
  local pattern = '^ ? ? ?' .. run .. run:sub(1, 1) .. '*%s*$'
  for last = first + 1, #lines do
    if lines[last]:match(pattern) then
      if ctx.options.code_blocks then
        ctx:highlight({ origin + first, base, origin + last, #lines[last] }, 'StrapsRenderCode')
        local lang = lines[first]:match('^ *' .. run .. '%s*([%w_]+)%s*$')
        if lang and last > first + 1 then
          pcall(captures, ctx, table.concat(lines, '\n', first + 1, last - 1), lang, origin + first + 1)
        end
      end
      return last + 1
    end
  end
  return #lines + 1
end

function M.render(block, ctx)
  if not M.matches(block) then return end
  local lines, origin = block.lines, block.range[1] - 1
  local i = 1
  while i <= #lines do
    local line, row = lines[i], origin + i
    local base = i == 1 and block.range[2] or 0
    local run = line:match('^ ? ? ?(```+)[^`]*$') or line:match('^ ? ? ?(~~~+)')
    local next_row = ctx.options.tables and base == 0 and render_table(ctx, lines, i, origin)
    if run then
      i = fence(ctx, lines, i, origin, base, run)
    elseif next_row then
      i = next_row
    else
      local heading = ctx.options.headings and line:match('^ ? ? ?(#+)%s+')
      if heading and #heading <= 6 then
        ctx:highlight({ row, base, row, base + #line }, 'StrapsRenderHeading')
      end
      inline(ctx, row, base, line)
      i = i + 1
    end
  end
end

return M
