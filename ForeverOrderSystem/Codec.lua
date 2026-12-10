local _, ns = ...

-- One order as one line of text, the same in an addon whisper and in a mail body:
-- "FOS1;<field>;<field>..." in the order of FIELDS. Unknown trailing fields are ignored.

local Codec = {}
ns.Codec = Codec

local TAG = "FOS1"
local FIELDS = {
  "id", "rev", "state", "cust", "crafter", "pub", "rid", "qty", "tip", "deliv",
  "own", "created", "expires", "meet", "digest", "when", "note", "acc",
}
local NUMERIC = {
  rev = true, pub = true, rid = true, qty = true, tip = true,
  created = true, expires = true, meet = true, digest = true, acc = true,
}
local STATES = { O = true, A = true, S = true, D = true, C = true, R = true }
local DELIVERIES = { M = true, T = true }

Codec.MAX_WHEN, Codec.MAX_NOTE = 45, 75

local function esc(s)
  return (tostring(s):gsub("[%%;|\r\n]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function unesc(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

Codec.esc, Codec.unesc = esc, unesc

function Codec.encode(o)
  local out = { TAG }
  for _, f in ipairs(FIELDS) do
    local v = o[f]
    if f == "own" then
      v = table.concat(v or {}, ",")
    elseif NUMERIC[f] then
      v = string.format("%d", v or 0)
    end
    out[#out + 1] = esc(v or "")
  end
  return table.concat(out, ";")
end

-- Finds the order line anywhere in `text` (a mail body has other lines around it).
function Codec.decode(text)
  if type(text) ~= "string" then return nil end
  local line = text:match(TAG .. ";[^\r\n]*")
  if not line then return nil end
  local parts = {}
  for field in (line .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = field end
  local o = {}
  for i, f in ipairs(FIELDS) do
    local raw = parts[i + 1]
    if raw == nil then return nil end
    if f == "own" then
      o.own = {}
      for id in raw:gmatch("%d+") do o.own[#o.own + 1] = tonumber(id) end
    elseif NUMERIC[f] then
      o[f] = tonumber(raw)
      if not o[f] or o[f] < 0 or o[f] ~= math.floor(o[f]) then return nil end
    else
      o[f] = unesc(raw)
    end
  end
  if not o.id:match("^%x%x%x%x%x%x%x%x$") or not STATES[o.state] or not DELIVERIES[o.deliv] then return nil end
  if o.cust == "" or o.rev < 1 or o.rid < 1 or o.qty < 1 or o.qty > 999 or o.pub > 2 then return nil end
  if o.cust == o.crafter then return nil end
  return o
end

-- Shortens the free text, then the own-reagent marks, until the line fits in `max` bytes.
function Codec.fit(o, max, clip)
  for _, f in ipairs({ "note", "when" }) do
    while #Codec.encode(o) > max and #o[f] > 0 do
      o[f] = clip(o[f], math.max(0, #o[f] - (#Codec.encode(o) - max)))
    end
  end
  while #Codec.encode(o) > max and #o.own > 0 do table.remove(o.own) end
  return #Codec.encode(o) <= max
end

-- A number that changes when a recipe's reagent list does.
function Codec.digest(mats)
  if not mats or #mats == 0 then return 0 end
  local parts = {}
  for i, m in ipairs(mats) do parts[i] = m.id .. "*" .. m.n end
  table.sort(parts)
  local s, h = table.concat(parts, ","), 7
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
  return h
end
