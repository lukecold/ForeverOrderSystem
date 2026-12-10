-- Run from the repository root: luajit tests/locale.lua
-- Every text the addon shows in Chinese has an English translation that is free of
-- Chinese, takes the same placeholders in the same order, and is used. Text reaches the
-- screen only through ns.L, or through the few tables whose entries the code looks up in
-- ns.L (THROUGH_L). What a screen shows in each language is checked by
-- tools/preview/overlaps.py.

local THROUGH_L = { STATE_TEXT = true, STATE_NEWS = true, TAB_NAMES = true, RULESET_NAMES = true,
  SUBJECT_TAGS = true }   -- not shown: the mail subject tags matched in either language

local FILES = {}
for line in io.lines("ForeverOrderSystem/ForeverOrderSystem.toc") do
  local file = line:match("^([%w_]+)%.lua%s*$")
  if file and file ~= "Locale" then FILES[#FILES + 1] = file end
end

local ns = {}
assert(loadfile("ForeverOrderSystem/Locale.lua"))("ForeverOrderSystem", ns)
local EN = ns.EN

local failures = {}
local function fail(...) failures[#failures + 1] = string.format(...) end

local function nonAscii(s) return s:find("[\128-\255]") ~= nil end
local function chinese(s)
  return s:find("[\228-\233][\128-\191][\128-\191]") or s:find("\239\188[\128-\191]") or s:find("\239\189[\128-\191]")
    or s:find("\227\128[\128-\191]")
end

local function placeholders(s)
  local out = {}
  for p in s:gsub("%%%%", ""):gmatch("%%[%-%d%.]*[sdfxq]") do out[#out + 1] = p end
  return table.concat(out, " ")
end

-- the string literals of a file and where they sit, comments left out
local used = {}
for _, file in ipairs(FILES) do
  local source = io.open("ForeverOrderSystem/" .. file .. ".lua"):read("*a")
  local lines = {}
  for line in (source .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  local inTable
  for n, line in ipairs(lines) do
    -- the line's string literals, read character by character, up to a comment
    local literals, i = {}, 1
    while i <= #line do
      local c = line:sub(i, i)
      if line:sub(i, i + 1) == "--" then break end
      if c == '"' then
        local start, buf = i, {}
        i = i + 1
        while i <= #line and line:sub(i, i) ~= '"' do
          local ch = line:sub(i, i)
          if ch == "\\" then
            local nxt = line:sub(i + 1, i + 1)
            buf[#buf + 1] = nxt == "n" and "\n" or nxt
            i = i + 2
          else
            buf[#buf + 1] = ch
            i = i + 1
          end
        end
        literals[#literals + 1] = { start = start, text = table.concat(buf) }
      end
      i = i + 1
    end
    local code = line
    local opened = code:match("local ([%u_]+) = {")
    if opened then inTable = opened end
    for _, lit in ipairs(literals) do
      local text = lit.text
      if nonAscii(text) then
        local before = line:sub(1, lit.start - 1)
        local viaL = before:match("L%[$") ~= nil or before:match("EN%[$") ~= nil
        if not viaL and not (inTable and THROUGH_L[inTable]) then
          fail("%s.lua:%d shows %q without ns.L", file, n, text)
        end
        if EN[text] == nil then
          fail("%s.lua:%d: no English for %q", file, n, text)
        end
        used[text] = true
      end
    end
    if inTable and (code:match("^}") or code:match("}%s*$")) then inTable = nil end
  end
end

for key, english in pairs(EN) do
  if chinese(english) then fail("the English for %q has Chinese in it: %q", key, english) end
  if placeholders(key) ~= placeholders(english) then
    fail("placeholders differ for %q: %q vs %q", key, placeholders(key), placeholders(english))
  end
  if not used[key] then fail("unused translation: %q", key) end
end

if #failures > 0 then
  for _, f in ipairs(failures) do print(f) end
  error(#failures .. " locale problems")
end
local n = 0
for _ in pairs(EN) do n = n + 1 end
print(n .. " translations checked")
