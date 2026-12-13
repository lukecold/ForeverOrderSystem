local ADDON, ns = ...

ns.ADDON = ADDON
ns.PREFIX_BASE = "FOS1"   -- ns.PREFIX is this plus the ruleset, set in Core

local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (getMeta and getMeta(ADDON, "Version")) or "dev"

-- Events

local frame = CreateFrame("Frame")
local handlers = {}

function ns.on(event, fn)
  if not handlers[event] then
    -- an event name this client does not know raises an error
    if not pcall(frame.RegisterEvent, frame, event) then return end
    handlers[event] = {}
  end
  table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do fn(...) end
end)

-- Values

-- The client can hand addons "secret" values, which must never be compared or indexed.
function ns.str(v)
  if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
  if type(v) ~= "string" then return nil end
  return v
end

function ns.now() return time() end

function ns.after(seconds, fn) C_Timer.After(seconds, fn) end

function ns.print(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff46bf72[" .. ns.L["代工订单"] .. "]|r " .. table.concat(parts, " "))
end

function ns.notify(text)
  ns.print(text)
  if SOUNDKIT and SOUNDKIT.TELL_MESSAGE then pcall(PlaySound, SOUNDKIT.TELL_MESSAGE) end
end

-- Cuts at a byte length without splitting a UTF-8 character.
function ns.clip(s, n)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    i = i - 1
  end
  return s:sub(1, i)
end

-- Adapted from ForeverCraftOrder by xpdemon (MIT; see LICENSE-ForeverCraftOrder).
-- Names: Forever has no realms and a character is "First Surname", in chat senders,
-- whisper targets and mail alike.

ns.FOREVER = WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT

local function surnameSeparator()
  local c = Constants and Constants.CharacterNameSeparatorConsts
  return (c and ns.str(c.CHARACTERNAME_SURNAME_SEPARATOR)) or " "
end

function ns.normName(name)
  name = ns.str(name)
  if not name or name == "" then return nil end
  if ns.FOREVER then return name end
  return Ambiguate and Ambiguate(name, "none") or name
end

local me
function ns.me()
  if not me then
    local first, second = UnitName("player")
    first, second = ns.str(first), ns.str(second)
    if not first then return nil end
    if ns.FOREVER and second and second ~= "" then
      me = first .. surnameSeparator() .. second
    else
      me = ns.normName(first)
    end
  end
  return me
end

-- A chat whisper the other player reads, not an addon message. Not sent while the game
-- locks addon chat (in combat or an instance).
function ns.whisper(name, text)
  local C = C_ChatInfo
  if C and C.InChatMessagingLockdown and C.InChatMessagingLockdown() then return false end
  local send = (C and C.SendChatMessage) or SendChatMessage
  return type(send) == "function" and pcall(send, text, "WHISPER", nil, name) or false
end

function ns.invite(name)
  local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
  if type(fn) ~= "function" or not pcall(fn, name) then
    ns.print(ns.L["这个客户端无法发出组队邀请。"])
    return
  end
  ns.print(string.format(ns.L["已邀请 %s 组队。"], name))
end

-- "毛料背包×2" or "Woolen Bag x2", as the client's language writes a quantity.
function ns.qty(name, n) return string.format(ns.L["%s×%d"], name, n) end

-- A reagent and its count where a row may cut the name short: English puts the count first
-- ("6x Large Glimmering Shard"), so a cut keeps it.
function ns.reagent(name, n)
  if ns.CHINESE then return ns.qty(name, n) end
  return n .. "x " .. name
end

-- A score out of 5 and how many orders it covers.
function ns.rating(avg, n) return string.format(ns.L["★%.1f(%d)"], avg, n) end

-- Money and time

function ns.money(copper)
  copper = math.floor(tonumber(copper) or 0)
  local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. ns.L["金"] end
  if s > 0 then parts[#parts + 1] = s .. ns.L["银"] end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. ns.L["铜"] end
  return table.concat(parts, " ")
end

function ns.fmtTime(t) return date("%m-%d %H:%M", t) end

-- "MM-DD HH:MM" in the player's local time; a date already past by a day means next year.
function ns.parseTime(text)
  local mo, d, h, mi = tostring(text or ""):match("^%s*(%d+)%D+(%d+)%D+(%d+)%D+(%d+)%s*$")
  mo, d, h, mi = tonumber(mo), tonumber(d), tonumber(h), tonumber(mi)
  if not mo or mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 then return nil end
  local now = ns.now()
  local year = tonumber(date("%Y", now))
  local t = time({ year = year, month = mo, day = d, hour = h, min = mi, sec = 0 })
  if t < now - 86400 then
    t = time({ year = year + 1, month = mo, day = d, hour = h, min = mi, sec = 0 })
  end
  return t
end

-- Items

function ns.itemName(id)
  local name
  if C_Item and C_Item.GetItemNameByID then name = ns.str(C_Item.GetItemNameByID(id)) end
  if not name and GetItemInfo then name = ns.str((GetItemInfo(id))) end
  if not name and C_Item and C_Item.RequestLoadItemDataByID then
    pcall(C_Item.RequestLoadItemDataByID, id)
  end
  return name or ("#" .. id)
end

-- UI refresh, debounced: many events can ask for one in the same frame.
local refreshQueued
function ns.refresh()
  if refreshQueued then return end
  refreshQueued = true
  ns.after(0.1, function()
    refreshQueued = false
    if ns.Reviews and ns.db and ns.Reviews.ensure() and ns.Comm then ns.Comm.announce() end
    if ns.UI and ns.UI.render then ns.UI.render() end
  end)
end

ns.on("GET_ITEM_INFO_RECEIVED", function() ns.refresh() end)
