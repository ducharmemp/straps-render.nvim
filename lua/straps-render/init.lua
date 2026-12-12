local api = vim.api
local blocks = require('straps-render.blocks')
local injections = require('straps-render.injections')
local M, registry, attached, watching, disabled = {}, {}, {}, {}, {}
local options = {}
local context = {}

function context:mark(row, col, opts)
  return api.nvim_buf_set_extmark(self.buf, self.ns, row, col, opts)
end

function context:highlight(range, group)
  return self:mark(range[1], range[2], { end_row = range[3], end_col = range[4], hl_group = group })
end

function context:text(row, col, chunks)
  return self:mark(row, col, { virt_text = chunks, virt_text_pos = 'inline' })
end

function context:lines(row, chunks, above)
  return self:mark(row, 0, { virt_lines = chunks, virt_lines_above = above })
end

function context:conceal(row, col, stop)
  return self:mark(row, col, { end_col = stop, conceal = '' })
end

local function buffer(buf)
  return (not buf or buf == 0) and api.nvim_get_current_buf() or buf
end

local function draw(buf, name, spec, regions)
  api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
  local opts = options[name] or {}
  if opts.enabled == false or attached[buf].off[name] then return end
  if spec.enable and not spec.enable(buf) then
    vim.notify_once('straps-render: ' .. name .. ' requires the Straps highlighter and setup before opening the session', vim.log.levels.WARN)
    return
  end
  local ctx = setmetatable({ buf = buf, ns = spec.ns, options = opts }, { __index = context })
  for _, block in ipairs(regions) do
    if not spec.matches or spec.matches(block) then spec.render(block, ctx) end
  end
end

function M.refresh(buf, only)
  buf = buffer(buf)
  if not attached[buf] or not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= 'straps' then return end
  local regions = blocks(buf)
  for name, spec in pairs(registry) do
    if not only or name == only then
      local ok, err = pcall(draw, buf, name, spec, regions)
      if not ok then
        api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
        vim.notify_once('straps-render: ' .. name .. ': ' .. tostring(err), vim.log.levels.ERROR)
      end
    end
  end
end

function M.register(name, spec)
  assert(type(spec.render) == 'function' and not registry[name], 'expected a new renderer with a render function')
  spec = vim.tbl_extend('force', spec, { ns = api.nvim_create_namespace('straps-render:' .. name) })
  registry[name] = spec
  for buf in pairs(attached) do M.refresh(buf, name) end
end

function M.set_enabled(name, enabled, buf)
  buf = buffer(buf)
  local spec = assert(registry[name], 'unknown renderer')
  local state = assert(attached[buf], 'buffer is not attached')
  state.off[name] = not enabled
  if not enabled and spec.disable then spec.disable(buf) end
  M.refresh(buf, name)
end

local function queue(buf)
  local state = attached[buf]
  if not state or state.pending then return end
  state.pending = true
  vim.defer_fn(function()
    state.pending = false
    if attached[buf] == state then M.refresh(buf) end
  end, 40)
end

function M.attach(buf)
  buf = buffer(buf)
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= 'straps' then return end
  disabled[buf] = nil
  attached[buf] = attached[buf] or { off = {} }
  if not watching[buf] then
    watching[buf] = api.nvim_buf_attach(buf, false, {
      on_lines = function() queue(buf) end,
      on_reload = function() queue(buf) end,
      on_detach = function() watching[buf] = nil end,
    })
  end
  M.refresh(buf)
end

function M.detach(buf)
  buf = buffer(buf)
  disabled[buf] = true
  if not attached[buf] then return end
  attached[buf] = nil
  for _, spec in pairs(registry) do
    api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
    if spec.disable then spec.disable(buf) end
  end
end

local function highlights()
  for name, style in pairs({ Bold = { bold = true }, Italic = { italic = true }, Strike = { strikethrough = true },
    Heading = { link = 'Title' }, Code = { link = 'String' }, Table = { link = 'Delimiter' } }) do
    style.default = true
    api.nvim_set_hl(0, 'StrapsRender' .. name, style)
  end
end

function M.setup(opts)
  for buf in pairs(attached) do M.detach(buf); disabled[buf] = nil end
  options = vim.tbl_deep_extend('force', { markdown = { tables = true, headings = true, code_blocks = true } }, (opts or {}).renderers or {})
  if options.markdown.enabled ~= false then injections.setup() end
  if not registry.markdown then
    local md = require('straps-render.markdown')
    M.register('markdown', { matches = md.matches, render = md.render, enable = injections.enable, disable = injections.disable })
  end
  highlights()
  local group = api.nvim_create_augroup('StrapsRender', { clear = true })
  api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
  local function consider(buf)
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'straps' and not disabled[buf] and not attached[buf] then M.attach(buf) end
  end
  api.nvim_create_autocmd({ 'FileType', 'BufWinEnter' }, { group = group, callback = function(ev)
    if vim.bo[ev.buf].filetype == 'straps' then
      vim.schedule(function() consider(ev.buf) end)
    elseif attached[ev.buf] or disabled[ev.buf] then
      M.detach(ev.buf)
      disabled[ev.buf] = nil
    end
  end })
  api.nvim_create_autocmd('BufUnload', { group = group, callback = function(ev)
    if attached[ev.buf] then M.detach(ev.buf) end
    disabled[ev.buf] = nil
  end })
  for _, buf in ipairs(api.nvim_list_bufs()) do consider(buf) end
  for name, action in pairs({ Enable = M.attach, Disable = M.detach, Refresh = M.refresh }) do
    api.nvim_create_user_command('StrapsRender' .. name, function() action() end, {})
  end
end

return M
