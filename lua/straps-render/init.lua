local api = vim.api
local blocks = require('straps-render.blocks')
local injections = require('straps-render.injections')
local sections = require('straps-render.sections')
local view = require('straps-render.view')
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
local function builtin_context(buf)
  local state = attached[buf]
  return setmetatable({ buf = buf, ns = builtin.ns, options = options.markdown or {}, bindings = state.bindings, tables = state.tables,
    width = state.view.width, wrap = state.view.wrap,
    revealed = view.revealed(buf) }, { __index = context })
end

local function scoped(buf, fn)
  local scopes = require('straps.registry')
  local previous = scopes.set_active_scope(buf)
  local ok, result = pcall(fn)
  scopes.set_active_scope(previous)
  return ok, result
end

local function draw_markdown(buf, pass)
  local state, markdown = attached[buf], require('straps-render.markdown')
  local bindings, current = builtin.bindings(), view.measure(buf, state.view)
  local unchanged = state.highlighter == vim.treesitter.highlighter.active[buf] and vim.deep_equal(state.bindings, bindings)
    and vim.deep_equal(state.view, current)
  state.bindings, state.view = bindings, current
  local changed = unchanged and pass.changed or nil
  local regions, start = pass.full, 0
  if changed then
    regions, start = blocks(buf, changed)
  elseif not regions then
    regions = blocks(buf)
    pass.full = regions
  end
  local ctx = builtin_context(buf)
  regions, ctx.divided = sections.take(buf, markdown.messages(regions), start, builtin.matches)
  local restart = markdown.prepare(state, ctx, start, regions, changed) or start
  while #state.tables > 0 and state.tables[#state.tables].first >= restart do table.remove(state.tables) end
  api.nvim_buf_clear_namespace(buf, builtin.ns, restart, -1)
  for _, block in ipairs(regions) do
    if builtin.matches(block) then builtin.render(block, ctx) end
  end
  return {}
end

local function draw(buf, name, spec, pass)
  if not enabled(buf, name) or (spec.enable and not spec.enable(buf)) then
    api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
    return
  end
  if spec == builtin then return draw_markdown(buf, pass) end
  pass.full = pass.full or blocks(buf)
  local ctx = setmetatable({ buf = buf, ns = spec.ns, options = options[name] or {}, persistent_ns = spec.persistent_ns,
    handles = attached[buf].handles[name], seen = {} }, { __index = context })
  local ok, err = pcall(function()
    api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
    for _, block in ipairs(pass.full) do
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
  local pass, drawn = { changed = changed }, nil
  local state = attached[buf]
  for name, spec in pairs(registry) do
    if spec.render and (not only or name == only) then
      local persistent = state.handles
      persistent[name] = persistent[name] or {}
      local ok, seen
      if spec == builtin then
        ok, seen = scoped(buf, function() return draw(buf, name, spec, pass) end)
        drawn = ok and seen ~= nil
        state.highlighter = drawn and vim.treesitter.highlighter.active[buf] or nil
        if not drawn then state.tables = {} end
      else
        ok, seen = pcall(draw, buf, name, spec, pass)
      end
      if attached[buf] ~= state then
        handles.prune(persistent[name])
        if api.nvim_buf_is_loaded(buf) then api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1) end
        return refresh(buf, name)
      end
      handles.prune(persistent[name], ok and seen or nil)
      if not ok then
        local err = seen
        api.nvim_buf_clear_namespace(buf, spec.ns, 0, -1)
        vim.notify_once('straps-render: ' .. name .. ': ' .. tostring(err), vim.log.levels.ERROR)
      end
    end
  end
  if drawn ~= nil and sections.finish(buf, drawn) then refresh(buf, 'markdown') end
end

function M.refresh(buf, only)
  sections.outside()
  buf = buffer(buf)
  if not only or only == 'markdown' then sections.retry(buf) end
  refresh(buf, only)
end

function M.add_section(name, spec)
  sections.outside()
  sections.add(name, spec)
  if builtin then
    for buf in pairs(attached) do refresh(buf, 'markdown') end
  end
end

local function outdated(buf, state)
  if not vim.deep_equal(state.view, view.measure(buf, state.view)) then return true end
  return vim.iter(state.tables):any(function(record) return require('straps-render.markdown').relabeled(buf, builtin.ns, record) end)
end

local function follow(buf)
  local state = attached[buf]
  if not state or state.pending or not state.tables[1] or not api.nvim_buf_is_loaded(buf) then return end
  local revealed = view.revealed(buf)
  local moved = vim.tbl_filter(function(record) 
    return record.source ~= revealed(record.first, record.last) or require('straps-render.markdown').relabeled(buf, builtin.ns, record)
  end, state.tables)
  if #moved == 0 then return end
  local ok, err = scoped(buf, function()
    local ctx = builtin_context(buf)
    for _, record in ipairs(moved) do require('straps-render.markdown').redraw(ctx, record, revealed(record.first, record.last)) end
  end)
  if not ok then
    vim.notify_once('straps-render: markdown: ' .. tostring(err), vim.log.levels.ERROR)
    refresh(buf, 'markdown')
  end
end

local checking = false
local function check_views()
  if checking then return end
  checking = true
  vim.schedule(function()
    checking = false
    for buf, state in pairs(attached) do
      if state.highlighter and not vim.deep_equal(state.view, view.measure(buf, state.view)) then refresh(buf, 'markdown') end
      follow(buf)
    end
  end)
end

function M.register(name, spec)
  sections.outside()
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
  sections.outside()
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
    if attached[buf] == state then
      refresh(buf, nil, changed)
      follow(buf)
    end
  end, 40)
end

local function attach(buf)
  buf = buffer(buf)
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= 'straps' then return end
  disabled[buf] = nil
  if not attached[buf] then
    attached[buf] = { off = {}, handles = {}, tables = {}, view = { wrap = false } }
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
          if attached[buf] and api.nvim_buf_is_loaded(buf) then attach(buf) end
        end)
      end,
    })
  end
  sections.retry(buf)
  refresh(buf)
  repaint(buf)
end

function M.attach(buf)
  sections.outside()
  attach(buf)
end

local function detach(buf, unloading)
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
  sections.release(buf)
  if not unloading then repaint(buf) end
end

function M.detach(buf)
  sections.outside()
  detach(buf)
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
  sections.outside()
  for buf in pairs(attached) do detach(buf); disabled[buf] = nil end
  options = vim.tbl_deep_extend('force', { markdown = { tables = true, headings = true, code_blocks = true, textobjects = true } }, (opts or {}).renderers or {})
  sections.configure(options.markdown.sections)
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
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'straps' and not disabled[buf] and not attached[buf] then attach(buf) end
  end
  api.nvim_create_autocmd({ 'FileType', 'BufWinEnter' }, { group = group, callback = function(ev)
    if vim.bo[ev.buf].filetype == 'straps' then
      vim.schedule(function() consider(ev.buf) end)
    elseif attached[ev.buf] or disabled[ev.buf] then
      detach(ev.buf)
      disabled[ev.buf] = nil
    end
  end })
  api.nvim_create_autocmd({ 'WinResized', 'WinNew', 'WinClosed', 'BufWinEnter', 'BufEnter' }, { group = group,
    callback = check_views })
  api.nvim_create_autocmd('OptionSet', { group = group, callback = check_views,
    pattern = { 'number', 'relativenumber', 'signcolumn', 'foldcolumn', 'statuscolumn', 'numberwidth', 'conceallevel', 'concealcursor' } })
  api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'ModeChanged' }, { group = group, callback = function()
    follow(api.nvim_get_current_buf())
  end })
  api.nvim_set_decoration_provider(api.nvim_create_namespace('straps-render-view'), { on_end = function()
    for buf, state in pairs(attached) do
      if api.nvim_buf_is_loaded(buf) and state.tables[1] and not state.pending and outdated(buf, state) then return check_views() end
    end
  end })
  api.nvim_create_autocmd('BufUnload', { group = group, callback = function(ev)
    if attached[ev.buf] then detach(ev.buf, true) end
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
