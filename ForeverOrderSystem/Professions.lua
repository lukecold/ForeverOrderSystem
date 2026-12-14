local _, ns = ...
local L = ns.L

-- A panel beside the profession window, for the profession the player is looking at: a
-- button to the addon's window, and for the selected recipe our listed prices and the orders
-- we could take. Two hosts, the same content:
-- - the game's window (ProfessionsFrame, from the load-on-demand Blizzard_Professions): a
--   window of the game's own kind, anchored outside its right edge; the game's frames are
--   left as they are;
-- - Daylight UI's own profession window, when the player uses it: the pane its API docks to
--   that window's right edge, in its look, following its recipe events.
-- Either shows only on the player's own professions, not on another player's linked one, a
-- guild's, or an NPC's.

local P = {}
ns.Professions = P

local W, H = 280, 510
local panel        -- beside the game's window
local pane         -- in Daylight UI's
local daylightRecipe
local dismissed    -- the player closed the panel; it stays shut until the profession window reopens

local function call(fn, ...)
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end

-- The recipe selected in the window, by the form's own record, else by the client.
local function selectedRecipe()
  local frame = _G.ProfessionsFrame
  local form = frame and frame.CraftingPage and frame.CraftingPage.SchematicForm
  local info = form and form.currentRecipeInfo
  local rid = type(info) == "table" and tonumber(info.recipeID) or nil
  if not rid then
    local ok, id = call(C_TradeSkillUI and C_TradeSkillUI.GetSelectedRecipeID)
    rid = ok and tonumber(id) or nil
  end
  return rid
end

-- Whether the window shows one of the player's own professions.
local function ownProfession()
  local T = C_TradeSkillUI
  for _, other in ipairs({ T and T.IsTradeSkillLinked, T and T.IsTradeSkillGuild, T and T.IsNPCCrafting }) do
    local ok, yes = call(other)
    if ok and yes then return false end
  end
  return true
end

-- Daylight UI's profession window, with our pane on it, is the one the player sees.
local function daylightOpen()
  return pane ~= nil and pane:IsVisible()
end

-- The profession window the player sees, beside which the panel sits: Glowey's Recipes' own
-- window while it is open (it keeps the game's open but see-through, off screen), else the
-- game's when it is really shown (Daylight UI keeps it open under a hidden frame).
local function host()
  local glowey = _G.DaylightRecipesWindow
  if type(glowey) == "table" and type(glowey.IsVisible) == "function" and glowey:IsVisible() then
    return glowey, "glowey"
  end
  local frame = _G.ProfessionsFrame
  if frame and frame:IsVisible() then return frame, "game" end
  return nil
end

local function wanted()
  local frame = _G.ProfessionsFrame
  -- the game's window runs the trade skill whichever window shows it
  if not (frame and frame:IsShown()) or not host() or daylightOpen() then return false end
  local page = frame.CraftingPage
  if page and not page:IsShown() then return false end
  return ownProfession()
end

-- Orders this character could take for `rid`, newest first.
local function openOrders(rid)
  local me, list = ns.me(), {}
  for _, o in pairs(ns.Orders.all()) do
    if o.rid == rid and o.cust ~= me and o.state == "O" and not o._unverified and not ns.Orders.expired(o)
      and (o.crafter == me or (o.pub ~= 0 and o.crafter == "")) then
      list[#list + 1] = o
    end
  end
  table.sort(list, function(a, b)
    if a.created ~= b.created then return a.created > b.created end
    return a.id < b.id
  end)
  return list
end

local function countOpen()
  local me, n = ns.me(), 0
  for _, o in pairs(ns.Orders.all()) do
    if o.cust ~= me and o.state == "O" and not o._unverified and not ns.Orders.expired(o)
      and (o.crafter == me or (o.pub ~= 0 and o.crafter == "")) then
      n = n + 1
    end
  end
  return n
end

-- The panel's content on `f`; `top` is where it starts below the host's own title.
local function fill(f, top)
  local k = ns.UI.kit
  local function at(y) return top + y end
  f.open = k.button(f, "", W - 24, function() ns.UI.show(ns.UI.TAB_PENDING) end)
  f.open:SetPoint("TOPLEFT", 12, at(-34))

  f.recipe = k.label(f, "", "GameFontNormal")
  f.recipe:SetPoint("TOPLEFT", 12, at(-68))
  f.recipe:SetWidth(W - 24)
  f.recipe:SetWordWrap(false)

  -- our prices for the selected recipe
  f.on = k.check(f, L["公开我的服务"])
  f.on:SetPoint("TOPLEFT", 8, at(-88))
  f.on:SetScript("OnClick", function(self)
    ns.Listings.setOn(self:GetChecked())
    ns.Comm.announce()
    ns.refresh()
  end)
  -- one price a row: the captions are long in some languages
  local ownLabel = k.label(f, L["自带材料价"])
  ownLabel:SetPoint("TOPLEFT", 12, at(-116))
  f.own = k.moneyInput(f, W - 24)
  f.own:SetPoint("TOPLEFT", 12, at(-130))
  local fullLabel = k.label(f, L["包料价"])
  fullLabel:SetPoint("TOPLEFT", 12, at(-170))
  f.full = k.moneyInput(f, W - 24)
  f.full:SetPoint("TOPLEFT", 12, at(-184))
  f.save = k.button(f, L["保存报价"], 120, function()
    local rid = f.rid
    if not rid then return end
    local ok, why = ns.Listings.set(rid, f.own:GetAmount(), f.full:GetAmount())
    if not ok then
      ns.print(k.listingRefused(why))
      return
    end
    ns.Comm.announce()
    ns.refresh()
  end)
  f.save:SetPoint("TOPLEFT", 12, at(-224))
  f.drop = k.button(f, L["不接这个"], 110, function()
    if f.rid and ns.Listings.set(f.rid, nil, nil) then
      f.own:Clear()
      f.full:Clear()
      ns.Comm.announce()
      ns.refresh()
    end
  end)
  f.drop:SetPoint("LEFT", f.save, "RIGHT", 8, 0)
  f.listed = k.label(f, "", "GameFontHighlightSmall")
  f.listed:SetPoint("TOPLEFT", 12, at(-252))
  f.listed:SetWidth(W - 24)

  -- the orders we could take for it
  f.ordersTitle = k.label(f, "", "GameFontNormal")
  f.ordersTitle:SetPoint("TOPLEFT", 12, at(-280))
  f.orders = k.makeList(f, W - 24, 150)
  f.orders:SetPoint("TOPLEFT", 12, at(-300))
  f.orders.onSelect = function(item) f.picked = item.key end
  f.take = k.button(f, L["接单"], 100, function()
    local o = f.picked and ns.Orders.get(f.picked)
    if o then ns.UI.accept(o) end
  end)
  f.take:SetPoint("BOTTOMLEFT", 12, 12)
  f.view = k.button(f, L["查看"], 100, function()
    if f.picked then ns.UI.show(ns.UI.TAB_PENDING, f.picked) end
  end)
  f.view:SetPoint("LEFT", f.take, "RIGHT", 8, 0)
  f.editors = { ownLabel, f.own, fullLabel, f.full, f.save, f.on, f.listed }
  return f
end

-- Beside the game's window: a window of its own kind, outside its right edge.
local function buildPanel()
  local f = CreateFrame("Frame", "ForeverOrderSystemProfessionPanel", UIParent, "ButtonFrameTemplate")
  if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
  if f.Inset then f.Inset:Hide() end
  f:SetSize(W, H)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    P.dropped()
  end)
  if f.SetTitle then f:SetTitle(L["代工订单"]) end
  f:Hide()
  if f.CloseButton then f.CloseButton:HookScript("OnClick", function() dismissed = true end) end
  fill(f, -14)
  ns.UI.skin(f)
  return f
end

local function paint(f, rid)
  local n = countOpen()
  f.open:SetText(n > 0 and string.format(L["打开代工订单（%d 个可接）"], n) or L["打开代工订单"])

  local known = rid and ns.Recipes.known(rid)
  for _, w in ipairs(f.editors) do w:SetShown(known) end
  f.drop:SetShown(false)
  if not rid then
    f.recipe:SetText(L["选一个配方，在这里登记报价、查看可接的订单。"])
  else
    f.recipe:SetText(ns.Recipes.name(rid))
  end

  local mine = ns.Listings.mine()
  if known then
    local p = mine.items[rid]
    if f.rid ~= rid then
      ns.UI.kit.showPrice(f.own, p and p.own)
      ns.UI.kit.showPrice(f.full, p and p.full)
      f.picked = nil
    end
    f.on:SetChecked(mine.on)
    f.drop:SetShown(p ~= nil)
    f.listed:SetText(p and (L["已登记："] .. ns.UI.kit.priceText(p)) or L["|cff808080这个配方还没有登记报价。|r"])
  end
  f.rid = rid

  local rows = {}
  for _, o in ipairs(rid and openOrders(rid) or {}) do
    rows[#rows + 1] = {
      key = o.id,
      left = o.cust,
      right = ns.qty("", o.qty):gsub("^%s+", "") .. "  " .. ns.money(o.tip),
    }
  end
  f.ordersTitle:SetText(string.format(L["可接的订单（%d）"], #rows))
  f.orders.selected = f.picked
  f.orders:SetItems(rows)
  f.take:SetShown(#rows > 0)
  f.view:SetShown(#rows > 0)
end


-- Where the panel starts, from its window's top right: the game's has profession tabs
-- hanging off its right edge.
local GAP = { game = 44, glowey = 8 }
local SNAP = 16   -- dropped this close to where it starts, it goes back there

-- Beside the window the player sees, where the player last dragged it or where it starts;
-- kept relative to that window, so it follows when the window moves.
local function place()
  local h, kind = host()
  if not h or not panel then return end
  local off = ns.db.panelOffset and ns.db.panelOffset[kind]
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", h, "TOPRIGHT", off and off.x or GAP[kind], off and off.y or 0)
end

-- After a drag: the spot as an offset from the window, in the panel's own units.
function P.dropped()
  local h, kind = host()
  if not h or not panel then return end
  local ps, hs = panel:GetEffectiveScale(), h:GetEffectiveScale()
  local x = (panel:GetLeft() * ps - h:GetRight() * hs) / ps
  local y = (panel:GetTop() * ps - h:GetTop() * hs) / ps
  ns.db.panelOffset = ns.db.panelOffset or {}
  if math.abs(x - GAP[kind]) < SNAP and math.abs(y) < SNAP then
    ns.db.panelOffset[kind] = nil
  else
    ns.db.panelOffset[kind] = { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
  if panel.SetUserPlaced then panel:SetUserPlaced(false) end
  place()
end

-- Glowey's Recipes makes its window when it first needs it: once it is there, its showing
-- and hiding move the panel to it and back.
local gloweyHooked = false
local function watchGlowey()
  local glowey = _G.DaylightRecipesWindow
  if gloweyHooked or type(glowey) ~= "table" or type(glowey.HookScript) ~= "function" then return end
  gloweyHooked = true
  glowey:HookScript("OnShow", function() P.render() end)
  glowey:HookScript("OnHide", function() P.render() end)
end

function P.render()
  -- another addon may load the profession window before our saved data is read
  if not ns.db then return end
  watchGlowey()
  if panel then
    if wanted() and not dismissed then
      place()
      panel:Show()
      paint(panel, selectedRecipe())
    else
      panel:Hide()
    end
  end
  if pane and pane:IsShown() and ownProfession() then paint(pane, daylightRecipe) end
end

local function attach()
  if panel or not _G.ProfessionsFrame then return end
  panel = buildPanel()
  local refresh = function() P.render() end
  if EventRegistry and EventRegistry.RegisterCallback then
    for _, event in ipairs({ "ProfessionsFrame.Show", "ProfessionsFrame.Hide", "Professions.ProfessionSelected",
      "Professions.ShowSelectedCraftingPage", "ProfessionsRecipeListMixin.Event.OnRecipeSelected" }) do
      pcall(EventRegistry.RegisterCallback, EventRegistry, event, refresh, P)
    end
  end
  local form = ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
  if form and type(form.Init) == "function" then hooksecurefunc(form, "Init", refresh) end
  ProfessionsFrame:HookScript("OnHide", function()
    dismissed = false
    panel:Hide()
  end)
  P.render()
end

ns.on("TRADE_SKILL_LIST_UPDATE", function() P.render() end)
ns.on("TRADE_SKILL_DATA_SOURCE_CHANGED", function() P.render() end)

-- Daylight UI's profession window, when the player uses it: its pane, its recipe events.
local function attachDaylight()
  local API = ns.UI.daylight()
  if pane or not API or not API.For then return end
  local ok, me = pcall(API.For, "ForeverOrderSystem")
  if not ok or type(me) ~= "table" or not me.AttachCraftPane or not me.On then return end
  local okPane, p = pcall(me.AttachCraftPane, W)
  if not okPane or not p then return end
  pane = p
  local title = ns.UI.kit.label(pane, L["代工订单"], "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -14)
  fill(pane, -14)
  ns.UI.skin(pane)
  me.On("CraftRecipeSelected", function(recipeID)
    daylightRecipe = tonumber(recipeID)
    P.render()
  end)
  me.On("CraftShown", function() P.render() end)
  me.On("CraftHidden", function() P.render() end)
  me.On("CraftProfessionChanged", function() daylightRecipe = nil P.render() end)
end

ns.on("PLAYER_LOGIN", attachDaylight)

if EventUtil and EventUtil.ContinueOnAddOnLoaded then
  EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", attach)
else
  ns.on("ADDON_LOADED", function(name)
    if name == "Blizzard_Professions" then attach() end
  end)
end
