vim.opt.rtp:prepend('straps')
vim.opt.rtp:prepend('straps-render.nvim')
local api, uv = vim.api, vim.uv
local renderer = require('straps-render')
local ui = require('straps.ui')
local state = require('straps.state')
local markdown = api.nvim_create_namespace('straps-render:markdown')
local header, keyed, folds, drafts, owned
local warmups, samples = 3, 21

local function measure(run, check, prepare)
  local times = {}
  for i = 1, warmups + samples do
    if prepare then prepare() end
    uv.update_time()
    local start = uv.hrtime()
    run(i)
    local elapsed = (uv.hrtime() - start) / 1e6
    if check then check(i) end
    if i > warmups then times[#times + 1] = elapsed end
  end
  table.sort(times)
  return ('%.4f/%.4f'):format(times[(samples + 1) / 2], times[math.ceil(samples * 0.95)])
end

local function transcript(size)
  local lines, tools = {}, {}
  while #lines + 20 <= size do
    local id = tostring(#tools + 1)
    tools[#tools + 1] = #lines + 5
    vim.list_extend(lines, {
      '%%[straps:user]%%', 'Check **module ' .. id .. '**.', '%%[straps:assistant]%%', 'Reading `module.lua`.',
      '%%[straps:tool_use]%% {"name":"read_file","id":"' .. id .. '"}', '{"path":"module.lua"}',
      '%%[straps:tool_result]%% {"id":"' .. id .. '"}', '1\treturn true', '%%[straps:assistant]%%', '## Result',
      '| Module | Status |', '|---|---|', '| `module.lua` | **ok** |', '', '```lua', 'return true', '```', '',
      'No *errors* found.', '',
    })
  end
  lines[#lines - 2] = 'Streaming'
  lines[#lines - 1] = '%%[straps:draft]%%'
  lines[#lines] = '*Next question*'
  return lines, { tools[1], tools[math.ceil(#tools / 2)], tools[#tools] }
end

local function opts(i)
  return { virt_text = { { 'sample ' .. i, 'Comment' } } }
end

local function register()
  renderer.register('bench', {
    header = function(info, chunks, handle)
      if info.kind == 'draft' then header, drafts = handle, drafts + 1 end
      return chunks
    end,
    fold = function(_, chunks)
      folds = folds + 1
      return chunks
    end,
  })
end

local function register_blocks()
  renderer.register('blocks', {
    render = function(block, ctx)
      if block.kind == 'draft' then keyed = ctx:persist('draft', block.range[1], 0, opts(0)) end
    end,
  })
end

local function register_section()
  renderer.add_section('bench', { find = function(block)
    if block.kind == 'user' and vim.startswith(block.lines[1], 'Check') then return block.range[1], block.range[3] end
  end, drawn = function(_, ranges) owned = #ranges end })
end

local function benchmark(size, mode)
  local buf = api.nvim_create_buf(false, true)
  api.nvim_set_current_buf(buf)
  local lines, tools = transcript(size)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = 'straps'
  vim.treesitter.start(buf, 'straps')
  header, keyed, folds, drafts = nil, nil, 0, 0
  local cold = measure(function() renderer.attach(buf) end, nil, function() renderer.detach(buf) end)
  local full = measure(function()
    header, keyed, folds = nil, nil, 0
    ui.apply_render(buf)
    renderer.refresh(buf)
    for _, lnum in ipairs(tools) do ui._fold_summary(buf, lnum, 80) end
  end, function()
    if mode ~= 'off' then assert(header and folds >= #tools, 'missing header or fold hook') end
    if mode == 'blocks' or mode == 'sections' then assert(keyed, 'missing draft handle') end
    if mode == 'sections' then assert(owned == math.floor(size / 20), 'missing section ranges') end
  end)

  local row, col = size - 3, #lines[size - 2]
  local stream = measure(function(i)
    local delta = ' **chunk' .. i .. '**'
    local pos = { row, col + 3 }
    local function rendered()
      for _, m in ipairs(api.nvim_buf_get_extmarks(buf, markdown, pos, pos, { details = true })) do
        if m[4].hl_group == 'StrapsRenderBold' and m[4].end_col == col + #delta - 2 then return true end
      end
      return false
    end
    state.append_text(buf, delta)
    assert(vim.wait(10000, rendered, 1), 'missing Markdown for chunk ' .. i)
    col = col + #delta
  end)

  local redraw, update = '-', '-'
  if mode ~= 'off' then
    drafts = 0
    redraw = measure(function() header:redraw() end, function(i) assert(drafts == i, 'draft header did not redraw') end)
  end
  if mode == 'blocks' or mode == 'sections' then
    update = measure(function(i) keyed:update(opts(i)) end, function(i)
      local pos = { size - 1, 0 }
      for _, m in ipairs(api.nvim_buf_get_extmarks(buf, -1, pos, pos, { details = true })) do
        local text = m[4].virt_text
        if text and text[1][1] == 'sample ' .. i then return end
      end
      error('missing keyed update ' .. i)
    end)
  end
  print(('%5d %-8s %18s %18s %18s %16s %16s\n'):format(size, mode, cold, full, stream, redraw, update))
  renderer.detach(buf)
  ui.detach_render(buf)
  api.nvim_buf_delete(buf, { force = true })
end

renderer.setup()
print(('median/p95 ms, n=%d, warmups=%d, stream includes 40ms debounce'):format(samples, warmups))
print(('lines hooks    %18s %18s %18s %16s %16s'):format('cold attach', 'full+3 folds', 'stream', 'header', 'keyed'))
for _, mode in ipairs({ 'off', 'hooks', 'blocks', 'sections' }) do
  if mode == 'hooks' then register() elseif mode == 'blocks' then register_blocks() elseif mode == 'sections' then register_section() end
  for _, size in ipairs({ 200, 2000, 8000 }) do benchmark(size, mode) end
end
