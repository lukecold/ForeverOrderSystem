local _, ns = ...

-- Public crafters' listings: the recipes a crafter offers and two prices for each, per
-- piece, in copper: `own` when the customer brings every reagent, `full` when the crafter
-- supplies them all. A missing price means the crafter does not take orders that way.
-- A listing comes first-hand from its crafter, or passed on by another player: then it
-- is marked unverified until the crafter is reached in person.

local Listings = {}
ns.Listings = Listings

Listings.MAX_ITEMS = 60
Listings.MAX_NOTE = 60
local MAX_PRICE = 1000000000
Listings.MAX_PRICE = MAX_PRICE
local KEEP = 30 * 86400
local UNVERIFIED_LIMIT, PER_RELAY = 200, 30

function Listings.mine()
  local c = ns.char()
  c.listing = c.listing or { on = false, note = "", items = {}, t = 0 }
  return c.listing
end

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- Prices of one recipe in our listing; 0 or nil takes that price away. Only a recipe
-- this character knows can be listed, at prices others accept (MAX_PRICE). Returns true,
-- or false and "unknown", "price" or "full".
function Listings.set(rid, own, full)
  local l = Listings.mine()
  own = (own and own > 0) and math.floor(own) or nil
  full = (full and full > 0) and math.floor(full) or nil
  if (own or 0) > MAX_PRICE or (full or 0) > MAX_PRICE then
    return false, "price"
  elseif not own and not full then
    l.items[rid] = nil
  elseif not ns.Recipes.known(rid) then
    return false, "unknown"
  elseif l.items[rid] or count(l.items) < Listings.MAX_ITEMS then
    l.items[rid] = { own = own, full = full }
  else
    return false, "full"
  end
  l.t = ns.now()
  return true
end

-- The recipes `name` offers that he can make: a recipe his recipe list lacks is left out,
-- whatever his listing says.
function Listings.offers(name)
  local l = Listings.of(name)
  local out = {}
  for rid, p in pairs(l and l.items or {}) do
    if ns.Recipes.listSays(name, rid) ~= false then out[rid] = p end
  end
  return out
end

-- What this character sends: its listing, without recipes it no longer knows.
function Listings.myItems()
  local out = {}
  for rid, p in pairs(Listings.mine().items) do
    if ns.Recipes.known(rid) then out[rid] = p end
  end
  return out
end

function Listings.setOn(on)
  local l = Listings.mine()
  l.on, l.t = on and true or false, ns.now()
end

function Listings.setNote(note)
  local l = Listings.mine()
  l.note, l.t = ns.clip(note or "", Listings.MAX_NOTE), ns.now()
end

-- "rid:own:full" for every item, sorted; 0 stands for a price not offered.
function Listings.entries(items)
  local list = {}
  for rid, p in pairs(items) do list[#list + 1] = string.format("%d:%d:%d", rid, p.own or 0, p.full or 0) end
  table.sort(list)
  return list
end

function Listings.parse(text, into)
  into = into or {}
  for rid, own, full in (text or ""):gmatch("(%d+):(%d+):(%d+)") do
    rid, own, full = tonumber(rid), tonumber(own), tonumber(full)
    if count(into) >= Listings.MAX_ITEMS then break end
    if rid > 0 and own <= MAX_PRICE and full <= MAX_PRICE and (own > 0 or full > 0) then
      into[rid] = { own = own > 0 and own or nil, full = full > 0 and full or nil }
    end
  end
  return into
end

function Listings.hashOf(note, t, items)
  local s, h = (note or "") .. "/" .. (t or 0) .. "/" .. table.concat(Listings.entries(items), ","), 7
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
  return h .. "." .. count(items)
end

-- What peers compare to know whether their copy of our listing is current; "0" when we
-- offer nothing.
function Listings.hash()
  local l = Listings.mine()
  local items = Listings.myItems()
  if not l.on or not next(items) then return "0" end
  return Listings.hashOf(l.note, l.t, items)
end

-- A player's listing: ours for one of our characters on this ruleset, else what we were
-- told. Nil when none.
function Listings.of(name)
  local char = ns.db.chars[name]
  if char then
    local l = char.listing
    if char.ruleset == ns.ruleset and l and l.on and next(l.items) then return l end
    return nil
  end
  return ns.world().listings[name]
end

-- Stores a listing `owner` sent (via nil) or `via` passed on. A passed-on listing never
-- replaces one from the owner, nor a newer one.
function Listings.receive(owner, rec, via)
  if owner == ns.me() or ns.db.chars[owner] then return false end
  local all = ns.world().listings
  local had = all[owner]
  if via then
    if had and (not had.unverified or (had.t or 0) >= rec.t) then return false end
    if not had then
      local total, fromVia = 0, 0
      for _, l in pairs(all) do
        if l.unverified then
          total = total + 1
          if l.via == via then fromVia = fromVia + 1 end
        end
      end
      if total >= UNVERIFIED_LIMIT or fromVia >= PER_RELAY then return false end
    end
    rec.unverified, rec.via = true, via
  else
    rec.unverified, rec.via = nil, nil
  end
  rec.got = ns.now()
  all[owner] = rec
  return true
end

function Listings.remove(owner) ns.world().listings[owner] = nil end

-- The price `name` asks for `rid`, given whether the customer brings every reagent (all)
-- or none of them. A mix goes by the full price. Returns copper or nil, and which price.
function Listings.price(name, rid, allOwn, noneOwn)
  local p = Listings.offers(name)[rid]
  if not p then return nil end
  if allOwn and not noneOwn then return p.own, "own" end
  return p.full, "full"
end

-- The players listing `rid`: { name, own, full, unverified }, cheapest first.
function Listings.forRecipe(rid)
  local out = {}
  local function add(name, l)
    local p = Listings.offers(name)[rid]
    if p then out[#out + 1] = { name = name, own = p.own, full = p.full, unverified = l.unverified } end
  end
  for name, l in pairs(ns.world().listings) do add(name, l) end
  for name in pairs(ns.db.chars) do
    local l = name ~= ns.me() and Listings.of(name)
    if l then add(name, l) end
  end
  table.sort(out, function(a, b)
    local pa, pb = a.full or a.own, b.full or b.own
    if pa ~= pb then return pa < pb end
    return a.name < b.name
  end)
  return out
end

function Listings.prune()
  local now = ns.now()
  for owner, l in pairs(ns.world().listings) do
    if now - (l.got or 0) > KEEP then ns.world().listings[owner] = nil end
  end
end
