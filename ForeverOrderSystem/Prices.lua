local _, ns = ...
local L = ns.L

-- Reference prices of items at the Auction House: the freshest of what this player saw
-- there, what Daylight UI's Auction House module remembers, and Auctionator's last scan.
-- Only shown to help a customer judge a commission; never sent to anyone.

local Prices = {}
ns.Prices = Prices

Prices.FRESH = 3600        -- older than this, a price shows when it was seen
local KEEP = 30 * 86400
local CALLER = "ForeverOrderSystem"

local function call(fn, ...)
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end

local function copper(v)
  return type(v) == "number" and v > 0 and math.floor(v) or nil
end

-- What this player saw at the Auction House, in this ruleset's world: itemID -> { p, t }.
local function sightings()
  local w = ns.world()
  if not w then return nil end
  w.prices = w.prices or {}
  return w.prices
end

local function note(found)
  local list = sightings()
  if not list then return end
  local now = ns.now()
  for itemID, p in pairs(found) do list[itemID] = { p = p, t = now } end
end

-- The lowest per-item price of each item in a batch of results.
local function lowest(found, itemID, p)
  p = copper(p)
  if type(itemID) ~= "number" or not p then return end
  if not found[itemID] or p < found[itemID] then found[itemID] = p end
end

local function browsed()
  local A = C_AuctionHouse
  local ok, results = call(A and A.GetBrowseResults)
  if not ok or type(results) ~= "table" then return end
  local found = {}
  for _, r in ipairs(results) do
    lowest(found, type(r.itemKey) == "table" and r.itemKey.itemID, r.minPrice)
  end
  note(found)
end

local function commodity(itemID)
  local A = C_AuctionHouse
  local ok, n = call(A and A.GetNumCommoditySearchResults, itemID)
  if not ok or type(n) ~= "number" then return end
  local found = {}
  for i = 1, n do
    local okRow, r = call(A.GetCommoditySearchResultInfo, itemID, i)
    if okRow and type(r) == "table" then lowest(found, itemID, r.unitPrice) end
  end
  note(found)
end

local function item(itemKey)
  local A = C_AuctionHouse
  local ok, n = call(A and A.GetNumItemSearchResults, itemKey)
  if not ok or type(n) ~= "number" or type(itemKey) ~= "table" then return end
  local found = {}
  for i = 1, n do
    local okRow, r = call(A.GetItemSearchResultInfo, itemKey, i)
    if okRow and type(r) == "table" and copper(r.buyoutAmount) then
      lowest(found, itemKey.itemID, r.buyoutAmount / math.max(1, tonumber(r.quantity) or 1))
    end
  end
  note(found)
end

ns.on("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", browsed)
ns.on("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", browsed)
ns.on("COMMODITY_SEARCH_RESULTS_UPDATED", commodity)
ns.on("COMMODITY_SEARCH_RESULTS_ADDED", commodity)
ns.on("ITEM_SEARCH_RESULTS_UPDATED", item)
ns.on("ITEM_SEARCH_RESULTS_ADDED", item)

function Prices.prune()
  local list = sightings()
  if not list then return end
  local now = ns.now()
  for itemID, s in pairs(list) do
    if type(s) ~= "table" or not s.t or now - s.t > KEEP then list[itemID] = nil end
  end
end

-- Daylight UI's Auction House module (DaylightUI.AuctionPrices.Item): price and when seen.
local function daylight(itemID)
  local P = type(DaylightUI) == "table" and DaylightUI.AuctionPrices
  local ok, p, at = call(type(P) == "table" and P.Item, itemID)
  p = ok and copper(p)
  if not p or type(at) ~= "number" then return nil end
  return { p = p, t = at }
end

-- Auctionator's public API (Auctionator.API.v1): its last scan's lowest price, aged in days.
local function auctionator(itemID)
  local a = type(Auctionator) == "table" and type(Auctionator.API) == "table" and Auctionator.API.v1
  if type(a) ~= "table" then return nil end
  local ok, p = call(a.GetAuctionPriceByItemID, CALLER, itemID)
  p = ok and copper(p)
  if not p then return nil end
  local okAge, days = call(a.GetAuctionAgeByItemID, CALLER, itemID)
  days = okAge and type(days) == "number" and math.max(0, math.floor(days)) or nil
  if not days then return nil end
  return { p = p, days = days }
end

-- An item's reference price: { p = copper, t = when seen } or, from Auctionator alone,
-- { p, days }; nil when no source has one. A day-old figure gives way to any exact sighting
-- from that day or later.
function Prices.get(itemID)
  if type(itemID) ~= "number" then return nil end
  local list = sightings()
  local best = list and list[itemID]
  local d = daylight(itemID)
  if d and (not best or d.t > best.t) then best = d end
  local a = auctionator(itemID)
  if a and (not best or ns.now() - best.t > (a.days + 1) * 86400) then best = a end
  return best
end

-- When an older price was seen ("3 小时前", "2 天前", "今天"); nil for one still fresh.
function Prices.age(rec)
  if not rec then return nil end
  if rec.days then
    return rec.days == 0 and L["今天"] or string.format(L["%d 天前"], rec.days)
  end
  local secs = ns.now() - rec.t
  if secs < Prices.FRESH then return nil end
  if secs < 86400 then return string.format(L["%d 小时前"], math.floor(secs / 3600)) end
  return string.format(L["%d 天前"], math.floor(secs / 86400))
end

-- The price as a list shows it: "12银", or "12银 3 小时前" with the age dimmed.
function Prices.text(rec)
  if not rec then return "" end
  local age = Prices.age(rec)
  return "|cffffd100" .. ns.money(rec.p) .. "|r" .. (age and (" |cff808080" .. age .. "|r") or "")
end
