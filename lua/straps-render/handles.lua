local api = vim.api
local M = {}
local handle = {}
handle.__index = handle

local function place(h, row, col, opts)
  local params = vim.tbl_extend('force', opts, {})
  params.id = h.id
  h.id = api.nvim_buf_set_extmark(h.buf, h.ns, row, col, params)
end

function handle:update(opts)
  if not self.id or not api.nvim_buf_is_loaded(self.buf) then return false end
  local pos = api.nvim_buf_get_extmark_by_id(self.buf, self.ns, self.id, {})
  if not pos[1] then return false end
  place(self, pos[1], pos[2], opts)
  return true
end

function M.persist(ctx, key, row, col, opts)
  assert(ctx.seen and type(key) == 'string' and not ctx.seen[key], 'expected one string key per decoration per pass')
  local h = ctx.handles[key] or setmetatable({ buf = ctx.buf, ns = ctx.persistent_ns }, handle)
  place(h, row, col, opts)
  ctx.handles[key], ctx.seen[key] = h, true
  return h
end

function M.prune(handles, seen)
  for key, h in pairs(handles or {}) do
    if not seen or not seen[key] then
      api.nvim_buf_del_extmark(h.buf, h.ns, h.id)
      handles[key], h.id = nil, nil
    end
  end
end

return M
