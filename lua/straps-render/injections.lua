local ts = vim.treesitter
local M, owners = {}, {}
local query

function M.setup()
  if query then return true end
  if not ts.language.add('straps') then return false end
  local sources = {}
  for _, path in ipairs(ts.query.get_files('straps', 'injections')) do
    sources[#sources + 1] = table.concat(vim.fn.readfile(path), '\n')
  end
  local source, count = table.concat(sources, '\n'):gsub('(%(#set!%s+injection%.language%s+"markdown"%))', '(#straps-native-markdown?) %1')
  if count ~= 1 then return false end
  ts.query.add_predicate('straps-native-markdown?', function(_, _, buf) return not owners[buf] end, { force = true })
  ts.query.set('straps', 'injections', source)
  query = ts.query.get('straps', 'injections')
  return true
end

function M.enable(buf)
  local active = ts.highlighter.active[buf]
  local parser = active and active.tree
  if not query or not parser or parser:lang() ~= 'straps' or parser._injection_query ~= query then
    owners[buf] = nil
    return false
  end
  if owners[buf] == parser then return true end
  owners[buf] = parser
  parser:invalidate(true)
  parser:parse(true)
  return true
end

function M.disable(buf)
  local parser = owners[buf]
  owners[buf] = nil
  if parser and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == 'straps' and ts.highlighter.active[buf] then
    parser:invalidate(true)
    parser:parse(true)
  end
end

return M
