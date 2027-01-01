return function(buf, renderer, check)
  local api = vim.api
  local ui = require('straps.ui')
  local ns = api.nvim_create_namespace('straps_render')
  local function header()
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
      if mark[2] == 0 and mark[4].virt_text then return mark end
    end
  end
  local function suffix()
    local chunks = header()[4].virt_text
    return chunks[#chunks][1]
  end
  local h, mark, frame, visible = nil, nil, 'A', true
  local function opts(label) return { virt_text = { { label, 'Title' } } } end
  renderer.register('badge', {
    header = function(info, chunks, handle)
      if info.kind ~= 'assistant' then return end
      h = handle
      chunks[#chunks + 1] = { frame, 'Title' }
      return chunks
    end,
    fold = function(info, chunks)
      if info.kind == 'tool_result' and info.attrs.is_error and info.width == 70 then
        chunks[2][2] = 'DiagnosticError'
        return chunks
      end
    end,
    render = function(block, ctx)
      if block.inline and visible then mark = ctx:persist('badge', 0, 0, opts('idle')) end
    end,
  })
  check('registered', suffix(), 'A', 'B')
  check('fold', ui._fold_summary(buf, 3, 70)[2][2], 'DiagnosticError', 'Title')
  local first = h
  renderer.register('suffix', { header = function(_, chunks)
    chunks[#chunks][1] = chunks[#chunks][1] .. '!'
    return chunks
  end })
  check('ordered', suffix(), 'A!', 'A')
  check('expired', first:redraw(), false, true)
  local md = api.nvim_create_namespace('straps-render:markdown')
  local function markdown_id() return api.nvim_buf_get_extmarks(buf, md, 0, -1, {})[1][1] end
  local original = markdown_id()
  renderer.register('persistent:badge', { render = function() end })
  renderer.refresh(buf, 'persistent:badge')
  check('namespace isolation', mark:update(opts('independent')), true, false)
  local remove = ui.add_decorator({ header = function() error('test') end, fold = function() return { { false } } end })
  check('invalid fold ignored', ui._fold_summary(buf, 3, 70)[2][2], 'DiagnosticError', 'Title')
  check('header failure isolated', h:redraw(), true, false)
  check('previous result retained', suffix(), 'A!', 'A')
  remove()
  frame = 'B'
  check('header redraw', h:redraw(), true, false)
  check('composed', suffix(), 'B!', 'B')
  check('persistent update', mark:update(opts('run')), true, false)
  local id, retained = mark.id, mark
  check('target text', api.nvim_buf_get_extmark_by_id(buf, mark.ns, id, { details = true })[3].virt_text[1][1], 'run', 'idle')
  check('no markdown redraw', markdown_id(), original, -1)
  renderer.refresh(buf)
  check('persisted', retained == mark and mark.id == id, true, false)
  visible = false
  renderer.refresh(buf, 'badge')
  check('omitted', retained:update(opts('late')), false, true)
  local current = header()
  api.nvim_buf_set_extmark(buf, ns, 0, 0, { id = current[1], virt_text = { { 'external', 'Title' } }, virt_text_pos = 'overlay' })
  check('external rewrite', h:redraw(), false, true)
  check('external stays', suffix(), 'external', 'B!')
  visible = true
  renderer.refresh(buf, 'badge')
  renderer.set_enabled('badge', false)
  check('disabled', mark:update(opts('late')), false, true)
  check('fold restored', ui._fold_summary(buf, 3, 70)[2][2] == 'DiagnosticError', false, true)
  renderer.set_enabled('badge', true)
  check('enabled', suffix(), 'B!', 'B')
  api.nvim_buf_set_lines(buf, 1, 2, false, { 'changed' })
  check('edited', h:redraw(), false, true)
  renderer.detach(buf)
  check('detached handle', mark:update(opts('late')), false, true)
  check('original header', suffix() == 'B!', false, true)
  renderer.attach(buf)
  local saved
  renderer.register('failure', { render = function(_, ctx)
    if not saved then
      saved = ctx
      ctx:persist('early', 0, 0, opts('early'))
      error('intentional test failure')
    end
  end })
  check('failed pass cleanup', #api.nvim_buf_get_extmarks(buf, saved.persistent_ns, 0, -1, {}), 0, 1)
  renderer.detach(buf)
  check('failed context expired', pcall(saved.persist, saved, 'late', 0, 0, opts('late')), false, true)
  renderer.attach(buf)
  check('attached', suffix(), 'B!', 'A')
  local action
  renderer.register('reattach', { render = function(block, ctx)
    if not block.inline then return end
    if action then
      local run = action
      action = nil
      run()
      ctx:mark(0, 0, opts('old'))
      ctx:persist('left', 0, 0, opts('left'))
    else
      ctx:mark(0, 0, opts('new'))
    end
  end })
  local function left(name)
    return #api.nvim_buf_get_extmarks(buf, api.nvim_create_namespace(name .. ':reattach'), 0, -1, {})
  end
  action = function() renderer.detach(buf); renderer.attach(buf) end
  renderer.refresh(buf, 'reattach')
  check('drawing of a new attachment stays', left('straps-render'), 1, 0)
  check('persistent mark of the old attachment', left('straps-render-persistent'), 0, 1)
  action = function() renderer.detach(buf) end
  renderer.refresh(buf, 'reattach')
  check('persistent mark after a detach while drawing', left('straps-render-persistent'), 0, 1)
  renderer.attach(buf)
  local temp = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(temp, 0, -1, false, { '%%[straps:assistant]%% text' })
  vim.bo[temp].filetype = 'straps'
  vim.treesitter.start(temp, 'straps')
  renderer.attach(temp)
  local old = mark
  check('second buffer', old.buf, temp, buf)
  api.nvim_buf_delete(temp, { force = true })
  check('unloaded', old:update(opts('late')), false, true)
end
