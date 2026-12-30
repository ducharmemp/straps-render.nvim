local api = vim.api
local blocks = require('straps-render.blocks')
local injections = require('straps-render.injections')
local M, registry, attached, watching, disabled = {}, {}, {}, {}, {}
local options = {}
local handles = require('straps-render.handles')
local context = { persist = handles.persist }
local decorated = false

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

local function enabled(buf, name)
  return attached[buf] and not attached[buf].off[name] and (options[name] or {}).enabled ~= false
end

local function repaint(buf)
  if decorated and vim.bo[buf].filetype == 'straps' then
    require('straps.ui').apply_render(buf)
    vim.cmd('redraw')
  end
end

local builtin
local function draw(buf, name, spec, pass)
  local state = attached[buf]
  local opts = options[name] or {}
  if not enabled(buf, name) or (spec.enable and not spec.enable(buf)) then
    api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
    return
  end
  local regions, start = nil, 0
  local bindings = spec == builtin and spec.bindings() or nil
  local unchanged = bindings and state.highlighter == vim.treesitter.highlighter.active[buf] and vim.deep_equal(state.bindings, bindings)
  state.bindings = bindings or state.bindings
  local changed = unchanged and pass.changed
  if changed then
    regions, start = blocks(buf, changed)
  else
    pass.full = pass.full or blocks(buf)
    regions = pass.full
  end
  local ctx = setmetatable({ buf = buf, ns = spec.ns, options = opts, persistent_ns = spec.persistent_ns,
    handles = attached[buf].handles[name], seen = {}, bindings = bindings }, { __index = context })
  local ok, err = pcall(function()
    local restart
    if spec == builtin then
      local markdown = require('straps-render.markdown')
      regions = markdown.messages(regions)
      restart = markdown.prepare(state, ctx, start, regions, changed)
    end
    api.nvim_buf_clear_namespace(buf, spec.ns, restart or start, -1)
    for _, block in ipairs(regions) do
      if not spec.matches or spec.matches(block) then spec.render(block, ctx) end
    end
  end)
  local seen = ctx.seen
  ctx.seen = nil
  if not ok then error(err, 0) end
  return seen
end

local function refresh(buf, only, changed)
  buf = buffer(buf)
  if not attached[buf] or not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= 'straps' then return end
  local pass = { changed = changed }
  for name, spec in pairs(registry) do
    if spec.render and (not only or name == only) then
      local persistent = attached[buf].handles
      persistent[name] = persistent[name] or {}
      local scopes = spec == builtin and require('straps.registry')
      local previous = scopes and scopes.set_active_scope(buf)
      local ok, seen = pcall(draw, buf, name, spec, pass)
      if scopes then scopes.set_active_scope(previous) end
      if spec == builtin then attached[buf].highlighter = ok and seen and vim.treesitter.highlighter.active[buf] or nil end
      handles.prune(persistent[name], ok and seen or nil)
      if not ok then
        local err = seen
        api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
        vim.notify_once('straps-render: ' .. name .. ': ' .. tostring(err), vim.log.levels.ERROR)
      end
    end
  end
end

function M.refresh(buf, only)
  refresh(buf, only)
end
function M.register(name, spec)
  assert(not registry[name] and (spec.render or spec.header or spec.fold), 'expected a new renderer with a callback')
  for _, key in ipairs({ 'render', 'header', 'fold' }) do
    assert(spec[key] == nil or type(spec[key]) == 'function', 'expected function for ' .. key)
  end
  if spec.header or spec.fold then
    local ui = require('straps.ui')
    assert(ui.add_decorator, 'update straps.nvim for header and fold decorators')
    local function wrap(fn)
      if fn then return function(info, ...)
        if enabled(info.buf, name) then return fn(info, ...) end
      end end
    end
    ui.add_decorator({ header = wrap(spec.header), fold = wrap(spec.fold) })
    decorated = true
  end
  spec = vim.tbl_extend('force', spec, { ns = api.nvim_create_namespace('straps-render:' .. name),
    persistent_ns = api.nvim_create_namespace('straps-render-persistent:' .. name) })
  registry[name] = spec
  for buf in pairs(attached) do
    M.refresh(buf, name)
    if spec.header or spec.fold then repaint(buf) end
  end
end

function M.set_enabled(name, enabled, buf)
  buf = buffer(buf)
  local spec = assert(registry[name], 'unknown renderer')
  local state = assert(attached[buf], 'buffer is not attached')
  state.off[name] = not enabled
  if not enabled and spec.disable then spec.disable(buf) end
  M.refresh(buf, name)
  if spec.header or spec.fold then repaint(buf) end
end

local function queue(buf, first)
  local state = attached[buf]
  if not state then return end
  state.first = math.min(first, state.first or first)
  if state.pending then return end
  state.pending = true
  vim.defer_fn(function()
    local changed = state.first
    state.pending, state.first = false, nil
    if attached[buf] == state then refresh(buf, nil, changed) end
  end, 40)
end

function M.attach(buf)
  buf = buffer(buf)
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= 'straps' then return end
  disabled[buf] = nil
  if not attached[buf] then
    attached[buf] = { off = {}, handles = {} }
    if builtin and options.markdown.enabled ~= false and options.markdown.textobjects then
      attached[buf].maps = require('straps-render.textobjects').install(buf)
    end
  end
  if not watching[buf] then
    watching[buf] = api.nvim_buf_attach(buf, false, {
      on_lines = function(_, _, _, first) queue(buf, first) end,
      on_reload = function() queue(buf, 0) end,
      on_detach = function()
        watching[buf] = nil
        vim.schedule(function()
          if attached[buf] and api.nvim_buf_is_loaded(buf) then M.attach(buf) end
        end)
      end,
    })
  end
  M.refresh(buf)
  repaint(buf)
end

function M.detach(buf, unloading)
  buf = buffer(buf)
  disabled[buf] = true
  if not attached[buf] then return end
  for _, group in pairs(attached[buf].handles) do handles.prune(group) end
  require('straps-render.textobjects').remove(buf, attached[buf].maps)
  attached[buf] = nil
  for _, spec in pairs(registry) do
    api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
    if spec.disable then spec.disable(buf) end
  end
  if not unloading then repaint(buf) end
end

local function highlights()
  for name, style in pairs({ Bold = { bold = true }, Italic = { italic = true }, Strike = { strikethrough = true },
    Link = { link = 'Underlined' }, Image = { link = 'Special' }, Quote = { link = 'Comment' },
    List = { link = 'Delimiter' }, Rule = { link = 'Delimiter' }, Task = { link = 'Todo' }, Checked = { link = 'DiagnosticOk' },
    Html = { link = 'PreProc' }, Break = { link = 'SpecialKey' },
    Heading = { link = 'Title' }, Code = { link = 'String' }, Table = { link = 'Delimiter' } }) do
    style.default = true
    api.nvim_set_hl(0, 'StrapsRender' .. name, style)
  end
end

local ready = false
function M.ready()
  return ready
end
function M.setup(opts)
  for buf in pairs(attached) do M.detach(buf); disabled[buf] = nil end
  options = vim.tbl_deep_extend('force', { markdown = { tables = true, headings = true, code_blocks = true, textobjects = true } }, (opts or {}).renderers or {})
  if options.markdown.enabled ~= false then injections.setup() end
  if not registry.markdown then
    local md = require('straps-render.markdown')
    md.define()
    M.register('markdown', { matches = md.matches, render = md.render, bindings = md.bindings,
      enable = injections.enable, disable = injections.disable })
    builtin = registry.markdown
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
    if attached[ev.buf] then M.detach(ev.buf, true) end
    disabled[ev.buf] = nil
  end })
  for _, buf in ipairs(api.nvim_list_bufs()) do consider(buf) end
  for name, command in pairs({
    Enable = { M.attach, 'show formatted Markdown in this session' },
    Disable = { M.detach, 'show the plain transcript in this session' },
    Refresh = { M.refresh, 'redraw the formatted Markdown in this session' },
  }) do
    api.nvim_create_user_command('StrapsRender' .. name, function() command[1]() end, { desc = 'straps-render: ' .. command[2] })
  end
  ready = true
end

return M
