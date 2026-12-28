local path = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')
local tests = vim.fs.dirname(path)
local escapes = { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;' }
local tags = { emph = 'em', strong = 'strong', strike = 'del' }

local function escape(text)
  return (text:gsub('[&<>"]', escapes))
end

local function url(text)
  return escape(text:gsub("[^a-zA-Z0-9!#$%%&'()*+,./:;=?@_~%-]", function(c) return ('%%%02X'):format(c:byte()) end))
end

local function element(tag, body, attributes)
  return '<' .. tag .. (attributes or '') .. '>' .. body .. '</' .. tag .. '>'
end

local function spans(nodes, alt)
  local out = {}
  for i, node in ipairs(nodes) do
    local kind = node.kind
    if kind == 'softbreak' or kind == 'linebreak' then
      out[i] = alt and ' ' or kind == 'softbreak' and '\n' or '<br />\n'
    elseif alt then
      out[i] = node.children and spans(node.children, true) or escape(node.literal)
    elseif kind == 'text' then
      out[i] = escape(node.literal)
    elseif kind == 'html' then
      out[i] = node.filtered and node.literal:gsub('^<', '&lt;') or node.literal
    elseif kind == 'code' then
      out[i] = element('code', escape(node.literal))
    elseif kind == 'link' or kind == 'image' then
      local title = node.title and node.title ~= '' and ' title="' .. escape(node.title) .. '"' or ''
      if kind == 'image' then
        out[i] = '<img src="' .. url(node.destination) .. '" alt="' .. spans(node.children, true) .. '"' .. title .. ' />'
      else
        out[i] = element('a', spans(node.children), ' href="' .. url(node.destination) .. '"' .. title)
      end
    else
      out[i] = element(assert(tags[kind], kind), spans(node.children))
    end
  end
  return table.concat(out)
end

local function grid(node)
  local function row(cells, tag)
    local out = {}
    for i, cell in ipairs(cells) do
      local alignment = node.align[i] and ' align="' .. node.align[i] .. '"' or ''
      out[i] = element(tag, spans(cell.spans), alignment) .. '\n'
    end
    return element('tr', '\n' .. table.concat(out)) .. '\n'
  end
  local head = element('thead', '\n' .. row(node.rows[1], 'th')) .. '\n'
  local body = {}
  for i = 3, #node.rows do table.insert(body, row(node.rows[i], 'td')) end
  return element('table', '\n' .. head .. (#body > 0 and element('tbody', '\n' .. table.concat(body)) .. '\n' or '')) .. '\n'
end

local function blocks(nodes, tight)
  local out = {}
  for i, node in ipairs(nodes) do
    local kind = node.kind
    if kind == 'paragraph' then
      local text = spans(node.spans)
      out[i] = tight and text or element('p', text) .. '\n'
    elseif kind == 'heading' then
      out[i] = element('h' .. node.level, spans(node.spans)) .. '\n'
    elseif kind == 'code' then
      local lang = (node.info or ''):match('%S+')
      local attr = lang and ' class="language-' .. escape(lang) .. '"' or ''
      out[i] = element('pre', element('code', escape(node.literal), attr)) .. '\n'
    elseif kind == 'html' then
      out[i] = node.filtered or node.literal
    elseif kind == 'rule' then
      out[i] = '<hr />\n'
    elseif kind == 'quote' then
      out[i] = element('blockquote', '\n' .. blocks(node.children)) .. '\n'
    elseif kind == 'table' then
      out[i] = grid(node)
    elseif kind == 'list' then
      local attr = node.ordered and node.start ~= 1 and ' start="' .. node.start .. '"' or ''
      out[i] = element(node.ordered and 'ol' or 'ul', '\n' .. blocks(node.children, node.tight), attr) .. '\n'
    elseif kind == 'item' then
      local first = node.children[1]
      local prefix = first and not (tight and first.kind == 'paragraph') and '\n' or ''
      if node.checked ~= nil then
        prefix = prefix .. '<input' .. (node.checked and ' checked=""' or '') .. ' disabled="" type="checkbox"> '
      end
      out[i] = element('li', prefix .. blocks(node.children, tight)) .. '\n'
    else
      error(kind)
    end
    if tight and i > 1 and nodes[i - 1].kind == 'paragraph' then out[i] = '\n' .. out[i] end
  end
  return table.concat(out)
end

local function extensions(page, ranges)
  local examples = {}
  local function column(body, lang)
    local text = assert(body:match('<pre><code class="language%-' .. lang .. '">(.-)</code></pre>'))
    return (text:gsub('<span class="space"> </span>', ' '):gsub('&lt;', '<'):gsub('&gt;', '>'):gsub('&quot;', '"'):gsub('&amp;', '&'))
  end
  for _, range in ipairs(ranges) do
    for number = range[1], range[2] do
      local marker = '<div class="example" id="example-' .. number .. '">'
      local start = assert(page:find(marker, 1, true), marker)
      local finish = page:find('<div class="example"', start + #marker, true) or #page + 1
      local body = page:sub(start, finish - 1)
      examples[#examples + 1] = { example = number, section = range[3], markdown = column(body, 'markdown'), html = column(body, 'html') }
    end
  end
  return examples
end

local function run(check)
  local function compare(name, gfm, ranges)
    local file = tests .. '/fixtures/' .. name .. (gfm and '.html' or '.json')
    local source = table.concat(vim.fn.readfile(file), '\n')
    local examples = gfm and extensions(source, ranges) or vim.json.decode(source)
    local document = require('straps-render.document')
    local index = 0
    for _, range in ipairs(ranges) do
      for number = range[1], range[2] do
        index = index + 1
        local example = examples[index]
        local label = name .. ' ' .. number
        assert(example and example.example == number, 'missing ' .. label)
        local lines = vim.split(example.markdown:gsub('\n$', ''), '\n', { plain = true })
        local ok, actual = pcall(function() return blocks(document(lines, gfm)) end)
        if not ok then actual = 'error: ' .. tostring(actual) end
        check(label .. ' ' .. example.section, actual, example.html, example.html .. '\n')
      end
    end
    assert(#examples == index, file)
  end
  compare('commonmark', false, { { 1, 652 } })
  compare('gfm', true, { { 198, 205, 'Tables' }, { 279, 280, 'Tasks' }, { 491, 493, 'Strikethrough' },
    { 622, 635, 'Autolinks' }, { 657, 657, 'Disallowed HTML' } })
end

if arg and arg[0] and vim.fn.fnamemodify(arg[0], ':p') == path then
  vim.opt.rtp:prepend(vim.fs.dirname(tests))
  local failures, total = 0, 0
  run(function(label, actual, expected)
    total = total + 1
    if actual ~= expected then
      failures = failures + 1
      print(label .. ': expected ' .. vim.json.encode(expected) .. ', got ' .. vim.json.encode(actual))
    end
  end)
  print(('%d of %d failed'):format(failures, total))
  if failures > 0 then vim.cmd('cquit') end
end

return function(check)
  run(check)
  local children = { { kind = 'text', literal = 'A & B' } }
  local link = { kind = 'link', destination = '/a b', children = children }
  local heading = { kind = 'heading', level = 2, spans = { link } }
  check('serialize link', blocks({ heading }), '<h2><a href="/a%20b">A &amp; B</a></h2>\n', '<h2><a href="/a b">A &amp; B</a></h2>\n')
  local paragraph = { kind = 'paragraph', spans = { { kind = 'strike', children = children } } }
  local item = { kind = 'item', children = { paragraph }, checked = false }
  local list = { kind = 'list', tight = true, children = { item } }
  local expected = '<ul>\n<li><input disabled="" type="checkbox"> <del>A &amp; B</del></li>\n</ul>\n'
  check('serialize task', blocks({ list }), expected, (expected:gsub('disabled', 'checked="" disabled')))
end
