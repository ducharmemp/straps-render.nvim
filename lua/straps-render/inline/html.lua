local M = {}
local disallowed = { title = true, textarea = true, style = true, xmp = true, iframe = true, noembed = true, noframes = true,
  script = true, plaintext = true }

function M.tag(s, i)
  i = i or 1
  local close = s:match('^</%a[%w-]*[ \t\r\n\f]*>()', i)
  if close then return close end
  local j = s:match('^<%a[%w-]*()', i)
  while j do
    local k = s:match('^[ \t\r\n\f]*()', j)
    local finish = s:match('^/?>()', k)
    if finish then return finish end
    if k == j then return end
    j = s:match('^[%a_:][%w_:%.%-]*()', k)
    if not j then return end
    local value = s:match('^[ \t\r\n\f]*=[ \t\r\n\f]*()', j)
    if value then
      j = s:match('^"[^"]*"()', value) or s:match("^'[^']*'()", value) or s:match('^[^ \t\r\n\f"\'=<>`]+()', value)
    end
  end
end

local function raw(s, i)
  local finish = M.tag(s, i)
  if finish then return finish, disallowed[s:match('^</?(%a[%w-]*)', i):lower()] end
  if s:sub(i, i + 3) == '<!--' then
    return s:match('^<!%-%-%-?>()', i) or s:match('^<!%-%-.-%-%->()', i)
  end
  return s:match('^<%?.-%?>()', i) or s:match('^<!%a[^>]*>()', i) or s:match('^<!%[CDATA%[.-%]%]>()', i)
end

local function email(address)
  local host = address:match("^[%w.!#$%%&'*+/=?^_`{|}~-]+@([%w.-]+)$")
  if not host or host:find('%.%.') or host:find('^%.') or host:find('%.$') then return false end
  for part in host:gmatch('[^.]+') do
    if #part > 63 or part:find('^%-') or part:find('%-$') then return false end
  end
  return true
end

local function autolink(s, i, after, prefix, angle)
  local start, stop = i - 1 + angle, after - 1 - angle
  local literal = s:sub(start + 1, stop)
  return {
    kind = 'link', autolink = true, start = i - 1, stop = after - 1, inner_start = start, inner_stop = stop,
    destination = prefix .. literal, children = { { kind = 'text', start = start, stop = stop, literal = literal } },
  }
end

function M.angle(s, i, gfm)
  local value, after = s:match('^<([^<>%c ]+)>()', i)
  if value then
    local scheme = value:match('^(%a[%w+.-]+):')
    if scheme and #scheme <= 32 then return autolink(s, i, after, '', 1) end
    if email(value) then return autolink(s, i, after, 'mailto:', 1) end
  end
  local finish, filtered = raw(s, i)
  if finish then
    return { kind = 'html', start = i - 1, stop = finish - 1, literal = s:sub(i, finish - 1), filtered = gfm and filtered or nil }
  end
end

local function url(s, i)
  if i > 1 and not s:find('^[%s*_~(]', i - 1) then return end
  local lead = s:sub(i, i + 7):lower()
  local scheme = lead:match('^https?://') or lead:match('^www%.')
  if not scheme then return end
  local start = scheme == 'www.' and 1 or #scheme + 1
  local value = s:match('^[^%s<]+', i)
  local _, opens = value:gsub('%(', '')
  local _, closes = value:gsub('%)', '')
  local last = #value
  while last > 0 do
    local c = value:sub(last, last)
    if c == ')' and closes > opens then closes = closes - 1
    elseif c == ';' then last = value:sub(1, last):find('&%a+;$') or last
    elseif not c:match('[?!.,:*_~]') then break end
    last = last - 1
  end
  local host = value:sub(1, last):match('^[%w_.%-]+', start)
  if not host or not host:find('^[%w_%-]+%.') or host:find('%.%.') or not host:find('[%w%-]+%.[%w%-]+$') then return end
  if host:match('([^.]+%.[^.]+)$'):find('_') then return end
  return autolink(s, i, i + last, scheme == 'www.' and 'http://' or '', 0)
end

function M.extended(s, i)
  local link = url(s, i)
  if link then return link end
  if i > 1 and s:find('^[%w._+%-]', i - 1) then return end
  local scheme = s:match('^mailto:', i) or s:match('^xmpp:', i)
  local address = i + (scheme and #scheme or 0)
  local start, host, after = s:match('^[%w._+%-]+@()([%w._%-]+)()', address)
  if not host then return end
  host = host:gsub('%.+$', '')
  if not host:find('%.') or not host:find('%w$') or s:sub(after, after) == '@' then return end
  local finish = start + #host
  if scheme == 'xmpp:' then finish = s:match('^/[%w@.]+()', finish) or finish end
  return autolink(s, i, finish, scheme and '' or 'mailto:', 0)
end

return M
