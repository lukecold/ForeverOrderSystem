local _, ns = ...

local UI = {}
ns.UI = UI
local L = ns.L

local WIDTH, HEIGHT = 860, 540
local LIST_W, ROW_H = 360, 18
local MAX_MATS = 10

local STATE_TEXT = {
  O = "开放", A = "已接单", S = "已寄出", D = "已完成", C = "已取消", R = "已拒绝",
}

local frame, pages, tabs = nil, {}, {}
local current = 1

-- Widgets

local function label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
  fs:SetJustifyH("LEFT")
  fs:SetText(text or "")
  return fs
end

local function button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width or 90, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function editBox(parent, width, maxBytes)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 20)
  e:SetAutoFocus(false)
  if maxBytes then e:SetMaxBytes(maxBytes + 1) end
  e:SetScript("OnEscapePressed", e.ClearFocus)
  e:SetScript("OnEnterPressed", e.ClearFocus)
  return e
end

-- Gold, silver and copper boxes, as the auction house and the game's crafting-order form take
-- a price (LargeMoneyInputFrameTemplate): GetAmount() and SetAmount() are in copper.
-- onUserChange runs when the player types into any of the three.
local function moneyInput(parent, width, onUserChange)
  local m = CreateFrame("Frame", nil, parent, "LargeMoneyInputFrameTemplate")
  m:SetSize(width or 200, 33)
  if onUserChange then
    for _, box in ipairs({ m.GoldBox, m.SilverBox, m.CopperBox }) do
      box:HookScript("OnTextChanged", function(_, user) if user then onUserChange() end end)
    end
  end
  return m
end

-- A listed price into the boxes: nil (not offered) leaves them empty.
local function showPrice(m, copper)
  if copper then m:SetAmount(copper) else m:Clear() end
end

local function check(parent, text)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetSize(22, 22)
  c.label = label(c, text, "GameFontHighlightSmall")
  c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
  return c
end

-- An inset, as the game's windows hold their lists and panes.
local function panel(parent, width, height)
  local p = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
  p:SetSize(width, height)
  return p
end

-- Daylight UI's plugin API (major version 1); nil without it.
local function daylight()
  local API = type(DaylightUI) == "table" and DaylightUI.API
  if type(API) ~= "table" or API.major ~= 1 then return nil end
  return API
end
UI.daylight = daylight

-- With Daylight UI, its skin engine gives our windows its look: it hands its kit to a skin
-- registered once, and windows made later are dressed with the kept kit. Without it the
-- windows keep the game's own look.
local daylightKit, skinAsked, skinWaiting, skinned = nil, false, {}, {}

local function dress(f)
  pcall(daylightKit.Window, f)
  pcall(daylightKit.Auto, f)
end

-- Called again after a window makes new controls, it dresses those: Kit.Auto skips what it dressed.
function UI.skin(f)
  if daylightKit then
    if skinned[f] then pcall(daylightKit.Auto, f) else dress(f) end
    skinned[f] = true
    return
  end
  if skinned[f] then return end
  local API = daylight()
  if not API or not API.For then return end
  skinned[f] = true
  skinWaiting[#skinWaiting + 1] = f
  if skinAsked then return end
  skinAsked = true
  local ok, me = pcall(API.For, "ForeverOrderSystem")
  if not ok or type(me) ~= "table" or not me.RegisterSkin then return end
  pcall(me.RegisterSkin, "ForeverOrderSystem", function(Kit)
    daylightKit = Kit
    for _, each in ipairs(skinWaiting) do dress(each) end
    skinWaiting = {}
  end)
end

-- A window of the game's own kind: its art, title bar and close button. Dragged by any part.
local function window(name, width, height, title, strata)
  local f = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
  if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
  -- each page lays out insets of its own
  if f.Inset then f.Inset:Hide() end
  f:SetSize(width, height)
  f:SetFrameStrata(strata or "HIGH")
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  if f.SetTitle then f:SetTitle(title or "") end
  if name then table.insert(UISpecialFrames, name) end
  return f
end

-- A scrolling list of { key, left, right } items; list.onSelect(item) on click.
local function makeList(parent, width, height)
  local list = panel(parent, width, height)
  list.items, list.offset, list.rows = {}, 0, {}
  local visible = math.floor((height - 8) / ROW_H)

  function list:Render()
    for i, row in ipairs(self.rows) do
      local item = self.items[i + self.offset]
      row.item = item
      if item then
        row.left:SetText(item.left)
        row.right:SetText(item.right or "")
        row.sel:SetShown(item.key == self.selected)
        row:Show()
      else
        row:Hide()
      end
    end
  end

  function list:SetItems(items)
    self.items = items
    self.offset = math.max(0, math.min(self.offset, #items - visible))
    self:Render()
  end

  for i = 1, visible do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(width - 10, ROW_H)
    row:SetPoint("TOPLEFT", 5, -4 - (i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(1, 0.82, 0, 0.18)
    row.right = label(row, "", "GameFontDisableSmall")
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetJustifyH("RIGHT")
    row.left = label(row, "", "GameFontHighlightSmall")
    row.left:SetPoint("LEFT", 4, 0)
    row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
    row.left:SetWordWrap(false)
    row:SetScript("OnClick", function(self)
      list.selected = self.item.key
      list:Render()
      if list.onSelect then list.onSelect(self.item) end
    end)
    list.rows[i] = row
  end

  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(self.offset - delta * 3, #self.items - visible))
    self:Render()
  end)
  return list
end

-- A one-line question with a text answer.
local promptFrame
local function prompt(title, default, onAccept)
  if not promptFrame then
    local p = window("ForeverOrderSystemPrompt", 360, 150, L["代工订单"], "DIALOG")
    p:SetPoint("CENTER", 0, 120)
    p.title = label(p, "", "GameFontHighlight")
    p.title:SetPoint("TOPLEFT", 16, -34)
    p.title:SetWidth(328)
    p.edit = editBox(p, 300)
    p.edit:SetPoint("TOPLEFT", 24, -84)
    p.ok = button(p, OKAY, 90, function()
      local cb, text = p.onAccept, p.edit:GetText()
      p:Hide()
      if cb then cb(text) end
    end)
    p.ok:SetPoint("BOTTOMRIGHT", p, "BOTTOM", -4, 10)
    p.cancel = button(p, CANCEL, 90, function() p:Hide() end)
    p.cancel:SetPoint("BOTTOMLEFT", p, "BOTTOM", 4, 10)
    p.edit:SetScript("OnEnterPressed", function() p.ok:Click() end)
    p.edit:SetScript("OnEscapePressed", function() p:Hide() end)
    promptFrame = p
    UI.skin(p)
  end
  promptFrame.title:SetText(title)
  promptFrame.edit:SetText(default or "")
  promptFrame.onAccept = onAccept
  promptFrame:Show()
  promptFrame.edit:SetFocus()
end

-- Order text

-- "★4.6(12)" for a list row, or "" when nobody has rated the player in that role.
local function stars(name, role)
  local avg, n = ns.Reviews.score(name, role)
  return avg and ("|cffffd100" .. ns.rating(avg, n) .. "|r") or ""
end

-- A price in gold for a list row: "2.5" for 2g 50s.
local function goldText(copper)
  return (string.format("%.2f", (copper or 0) / 10000):gsub("%.?0+$", ""))
end

-- Why Listings.set refused a price, for the chat frame.
local function listingRefused(why)
  if why == "unknown" then return L["你不会这个配方，不能登记。"] end
  if why == "price" then return string.format(L["价格不能超过 %s。"], ns.money(ns.Listings.MAX_PRICE)) end
  return string.format(L["最多登记 %d 个配方。"], ns.Listings.MAX_ITEMS)
end

-- What a recipe's reagents and its item go for at the Auction House, as far as known;
-- `own`: the reagents the customer brings.
local function costText(rid, mats, own)
  local all, crafter, missing = 0, 0, 0
  for _, m in ipairs(mats) do
    local rec = ns.Prices.get(m.id)
    if rec then
      all = all + rec.p * m.n
      if not own[m.id] then crafter = crafter + rec.p * m.n end
    else
      missing = missing + 1
    end
  end
  local made = ns.Recipes.output(rid)
  local madePrice = made and ns.Prices.get(made)
  if missing == #mats and not madePrice then
    return L["|cff808080还没有参考价：在拍卖行搜一下这些材料，或用拍卖行插件扫描一次。|r"]
  end
  local parts = {}
  if missing < #mats then
    parts[#parts + 1] = string.format(L["材料每件约 %s"], ns.money(all))
    if crafter ~= all then parts[#parts + 1] = string.format(L["工匠出的约 %s"], ns.money(crafter)) end
    if missing > 0 then parts[#parts + 1] = string.format(L["%d 种没有价格"], missing) end
  end
  if madePrice then parts[#parts + 1] = L["成品 "] .. ns.Prices.text(madePrice) end
  return L["参考价："] .. table.concat(parts, L["，"])
end

-- "自带 1金 · 包料 3金", a listed recipe's two prices.
local function priceText(p)
  local parts = {}
  if p.own then parts[#parts + 1] = L["自带 "] .. ns.money(p.own) end
  if p.full then parts[#parts + 1] = L["包料 "] .. ns.money(p.full) end
  return table.concat(parts, L[" · "])
end

-- Recipe rows under their categories, as the profession window shows them: the
-- categories in the window's order, each recipe in its place there. A folded category
-- shows its header alone, unless a search is on. Rows are { key = rid, left, right }.
local OTHER_CAT = "?"
local function grouped(prof, rows, searching)
  local groups, order, any = {}, {}, false
  for _, r in ipairs(rows) do
    local m = ns.Recipes.meta(r.key)
    local key = m and ns.Recipes.category(m.c) and m.c or OTHER_CAT
    if key ~= OTHER_CAT then any = true end
    if not groups[key] then
      groups[key] = {}
      order[#order + 1] = key
    end
    r.pos = m and m.o or math.huge
    table.insert(groups[key], r)
  end
  local function byPlace(a, b)
    if a.pos ~= b.pos then return a.pos < b.pos end
    if a.left ~= b.left then return a.left < b.left end
    return a.key < b.key
  end
  -- nothing known about categories (old data): one plain list by name
  if not any then
    table.sort(rows, byPlace)
    return rows
  end
  table.sort(order, function(a, b)
    local ca, cb = ns.Recipes.category(a), ns.Recipes.category(b)
    local oa, ob = ca and ca.o or math.huge, cb and cb.o or math.huge
    if oa ~= ob then return oa < ob end
    return a < b
  end)
  local out = {}
  for _, key in ipairs(order) do
    local list = groups[key]
    table.sort(list, byPlace)
    local c = ns.Recipes.category(key)
    local foldKey = prof .. "|" .. key
    local folded = ns.db.folded[foldKey] and not searching
    out[#out + 1] = {
      key = "cat:" .. foldKey, header = foldKey,
      left = "|cffffd100" .. (folded and "+ " or "- ") .. ns.Recipes.categoryName(key) .. "|r",
      right = "|cffffd100" .. #list .. "|r",
    }
    if not folded then
      for _, r in ipairs(list) do out[#out + 1] = r end
    end
  end
  return out
end

-- Folds or unfolds a category of a grouped list.
local function toggleFold(foldKey)
  ns.db.folded[foldKey] = not ns.db.folded[foldKey] or nil
end

local function scoreText(score)
  if score == 0 then return string.format(L["默认 %d 分（未评价）"], ns.Reviews.DEFAULT_SCORE) end
  return string.format(L["%d 分"], score)
end

local function stateText(o)
  if ns.Orders.expired(o) then return L["已过期"] end
  if o._unverified then return L["未核实"] end
  local mine = ns.Reviews.get(o)
  if mine and mine.score == 0 then return L[STATE_TEXT[o.state]] .. L[" · 待评价"] end
  return L[STATE_TEXT[o.state]]
end

local function matsLines(o)
  local mats, source = ns.Recipes.mats(o.rid)
  if not mats then return { L["材料：未知（客户端没有返回这个配方的材料）"] } end
  local own = {}
  for _, id in ipairs(o.own) do own[id] = true end
  local lines = { L["材料（每件）："] }
  for _, m in ipairs(mats) do
    lines[#lines + 1] = string.format("  %s  %s", ns.qty(ns.itemName(m.id), m.n),
      own[m.id] and L["|cff40c040顾客自备|r"] or L["|cffaaaaaa工匠出|r"])
  end
  if source == "cache" then lines[#lines + 1] = L["|cffaaaaaa（材料来自上次读到的专业窗口）|r"] end
  if o.digest ~= 0 and ns.Codec.digest(mats) ~= o.digest then
    lines[#lines + 1] = L["|cffff8040配方材料在下单后有变动，请和对方确认。|r"]
  end
  return lines
end

local function describe(o)
  local me = ns.me()
  local lines = {
    "|cffffd100" .. ns.qty(ns.Recipes.name(o.rid), o.qty) .. "|r",
    L["状态："] .. stateText(o),
    L["顾客："] .. o.cust .. "  |cffaaaaaa" .. ns.Reviews.line(o.cust, ns.Reviews.CUSTOMER) .. "|r",
    L["工匠："] .. (o.crafter ~= "" and (o.crafter .. "  |cffaaaaaa" .. ns.Reviews.line(o.crafter, ns.Reviews.CRAFTER) .. "|r")
      or (o.pub == 2 and L["仅顾客的公会成员可以接"] or L["公开，谁都可以接"])),
    L["佣金："] .. ns.money(o.tip),
    L["交付："] .. (o.deliv == "M" and L["付费邮件"] or L["见面交易"]),
  }
  if o._unverified then
    lines[#lines + 1] = string.format(L["|cffff8040未核实：这个订单由 %s 转发，不是顾客本人发来的。|r"], o._via or "?")
    lines[#lines + 1] = L["|cffaaaaaa为什么：顾客下线后，公开订单靠其他玩家转发才能传到你这里，而转发的人可以改动甚至凭空编造订单；顾客也可能已经取消，或已被别人接走。插件只相信顾客本人发来的内容，所以要等顾客上线，由插件自动向他确认：确认是他的订单就可以接，他不认就自动删除。|r"]
  end
  if o.when ~= "" then lines[#lines + 1] = L["可见面时间："] .. o.when end
  if o.meet > 0 then lines[#lines + 1] = L["约定时间："] .. ns.fmtTime(o.meet) end
  if o.note ~= "" then lines[#lines + 1] = L["备注："] .. o.note end
  local mine = ns.Reviews.get(o)
  if mine then
    lines[#lines + 1] = L["我的评价："] .. scoreText(mine.score) .. (mine.text ~= "" and ("  " .. mine.text) or "")
  end
  lines[#lines + 1] = L["下单："] .. ns.fmtTime(o.created) .. "  " .. L["过期："] .. ns.fmtTime(o.expires)
  lines[#lines + 1] = ""
  for _, line in ipairs(matsLines(o)) do lines[#lines + 1] = line end
  local peer = ns.Orders.counterpart(o, me)
  if peer and not ns.Orders.acked(o, peer) then
    lines[#lines + 1] = ""
    if ns.Comm.awaiting(o) then
      lines[#lines + 1] = L["正在发给对方……"]
    else
      lines[#lines + 1] = L["|cffff8040对方还没收到最新状态（可能不在线）。到邮箱点“寄订单邮件”，或等对方上线自动同步。|r"]
    end
  end
  return table.concat(lines, "\n")
end

local TAB_PENDING, TAB_TAKEN = 3, 4

local function act(o, action, arg)
  local changed = ns.Orders.apply(o.id, action, ns.me(), arg)
  if changed then ns.Comm.push(changed) end
  if changed and action == "accept" then
    -- the customer hears it at once in chat, addon or not
    if ns.Comm.isOnline(o.cust) then
      local text = string.format(L["[代工订单] 我接了你的订单：%s×%d"], ns.Recipes.name(o.rid), o.qty)
      if o.meet > 0 then text = text .. string.format(L["，约 %s 见面"], ns.fmtTime(o.meet)) end
      if not ns.whisper(o.cust, text .. L["。"]) then ns.print(L["现在不能发密语（战斗或副本中），对方会通过插件收到接单通知。"]) end
    end
    -- a job just taken moves from the open orders to ours: follow it there
    UI.show(TAB_TAKEN, o.id)
  end
  ns.refresh()
end

local function acceptOrder(o)
  if o.deliv ~= "T" then return act(o, "accept") end
  local hint = o.when ~= "" and (L["顾客可见面时间："] .. o.when .. "\n") or ""
  prompt(hint .. L["约定见面时间（月-日 时:分，如 12-10 20:30）："], date("%m-%d %H:%M", ns.now() + 3600), function(text)
    local t = ns.parseTime(text)
    if not t then
      ns.print(L["时间格式不对，应为 月-日 时:分。"])
      return
    end
    act(o, "accept", t)
  end)
end

-- The buttons an order offers to this character, in order.
local function actionsFor(o)
  local me, list = ns.me(), {}
  local function add(text, fn) list[#list + 1] = { text = text, fn = fn } end
  local O = ns.Orders
  if O.can(o, "accept", me) then add(L["接单"], function() acceptOrder(o) end) end
  if O.can(o, "reject", me) then add(L["拒绝"], function() act(o, "reject") end) end
  if o.crafter == me and o.state == "A" and o.deliv == "M" then
    add(L["到付寄出"], function() ns.Mail.ship(o) end)
  end
  if O.can(o, "done", me) then add(L["完成"], function() act(o, "done") end) end
  if O.can(o, "abandon", me) then add(L["放弃"], function() act(o, "abandon") end) end
  if O.can(o, "cancel", me) then add(L["取消订单"], function() act(o, "cancel") end) end
  local peer = O.counterpart(o, me)
  if peer and not O.acked(o, peer) and not ns.Comm.awaiting(o) then
    add(L["寄订单邮件"], function() ns.Mail.sendOrder(o) end)
  end
  if peer then
    add(L["密语"], function()
      if ChatFrame_SendTell then pcall(ChatFrame_SendTell, peer) end
    end)
  end
  -- once a crafter has the order, the two usually meet or trade
  if peer and (o.state == "A" or o.state == "S") then
    add(L["一键组队"], function() ns.invite(peer) end)
  end
  local other = peer or (o.cust ~= me and o.cust) or nil
  if other then
    add(L["对方档案"], function()
      UI.profile(other, other == o.cust and ns.Reviews.CUSTOMER or ns.Reviews.CRAFTER)
    end)
  end
  if O.can(o, "fail", me) then add(L["交易失败"], function() act(o, "fail") end) end
  local mine = ns.Reviews.get(o)
  if mine then
    add(mine.score == 0 and L["评价此单"] or L["修改评价"], function() UI.rate(o) end)
  end
  if O.ended(o) or O.expired(o) or o._unverified then
    add(L["删除"], function()
      O.remove(o.id)
      ns.refresh()
    end)
  end
  return list
end

-- Order pages ("my orders" and "my jobs") share one layout.

local function orderPage(parent, filter, emptyText)
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  page.list = makeList(page, LIST_W, HEIGHT - 90)
  page.list:SetPoint("TOPLEFT", 12, -62)
  page.detail = label(page, "", "GameFontHighlightSmall")
  page.detail:SetPoint("TOPLEFT", page.list, "TOPRIGHT", 14, -4)
  page.detail:SetWidth(WIDTH - LIST_W - 44)
  page.detail:SetJustifyV("TOP")
  page.detail:SetSpacing(3)
  page.buttons = {}
  for i = 1, 8 do
    local b = button(page, "", 100, function(self) if self.fn then self.fn() end end)
    b:SetPoint("BOTTOMLEFT", page.list, "BOTTOMRIGHT", 14 + ((i - 1) % 4) * 106, i > 4 and 0 or 26)
    page.buttons[i] = b
  end
  page.list.onSelect = function() page:Render() end

  function page:Render()
    local me, items = ns.me(), {}
    local orders = {}
    for _, o in pairs(ns.Orders.all()) do
      if filter(o, me) then orders[#orders + 1] = o end
    end
    -- newest change first; the order id keeps equal times in a fixed order
    table.sort(orders, function(a, b)
      local ta, tb = a._t or a.created, b._t or b.created
      if ta ~= tb then return ta > tb end
      return a.id < b.id
    end)
    for _, o in ipairs(orders) do
      local who = o.cust == me and (o.crafter ~= "" and o.crafter or (o.pub == 2 and L["公会"] or L["公开"])) or o.cust
      items[#items + 1] = {
        key = o.id,
        left = ns.qty(ns.Recipes.name(o.rid), o.qty) .. "  |cffaaaaaa" .. who .. "|r",
        right = stateText(o),
      }
    end
    self.list:SetItems(items)
    local o = self.list.selected and ns.Orders.get(self.list.selected)
    if o and not filter(o, me) then o = nil end
    self.detail:SetText(o and describe(o) or (#orders == 0 and emptyText or L["从左边选一个订单。"]))
    local actions = o and actionsFor(o) or {}
    for i, b in ipairs(self.buttons) do
      local a = actions[i]
      b.fn = a and a.fn
      b:SetText(a and a.text or "")
      b:SetShown(a ~= nil)
    end
  end
  return page
end

-- New order page

local function newOrderPage(parent)
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  local form = { own = {}, deliv = "M", scope = "all", crafter = nil }
  local PROF_W = 104
  local OTHER = L["其他"]

  -- the label sets where the box starts, so a longer word in another language still fits
  local searchLabel = label(page, L["搜索"])
  searchLabel:SetPoint("TOPLEFT", 16, -66)
  page.search = editBox(page, LIST_W - 100)
  page.search:SetPoint("LEFT", searchLabel, "RIGHT", 12, 0)
  page.search:SetScript("OnTextChanged", function() page:Render() end)

  page.profs = makeList(page, PROF_W, HEIGHT - 116)
  page.profs:SetPoint("TOPLEFT", 12, -88)
  page.profs.onSelect = function(item)
    page.prof = item.key
    page:Render()
  end
  page.list = makeList(page, LIST_W - PROF_W - 4, HEIGHT - 116)
  page.list:SetPoint("TOPLEFT", page.profs, "TOPRIGHT", 4, 0)

  local x = LIST_W + 26
  local FIELD = 128   -- where the fields start, after their captions
  page.title = label(page, "", "GameFontNormal")
  page.title:SetPoint("TOPLEFT", x, -64)
  page.matsHint = label(page, "", "GameFontHighlightSmall")
  page.matsHint:SetPoint("TOPLEFT", x, -84)
  page.matsHint:SetWidth(WIDTH - x - 20)

  page.mats = {}
  for i = 1, MAX_MATS do
    local c = check(page, "")
    -- the reference price at the column's end; a long reagent name is cut short before it
    c.price = label(c, "", "GameFontHighlightSmall")
    c.price:SetPoint("RIGHT", c, "LEFT", 210, 0)
    c.price:SetJustifyH("RIGHT")
    c.price:SetWordWrap(false)
    c.label:SetPoint("RIGHT", c.price, "LEFT", -4, 0)
    c.label:SetWordWrap(false)
    c:SetPoint("TOPLEFT", x + ((i - 1) % 2) * 215, -100 - math.floor((i - 1) / 2) * 22)
    c:SetScript("OnClick", function(self)
      form.own[self.itemID] = self:GetChecked() and true or nil
      page:Render()
    end)
    page.mats[i] = c
  end
  -- the reagents' reference cost, on the row after the last reagent
  page.matsCost = label(page, "", "GameFontHighlightSmall")
  page.matsCost:SetWidth(WIDTH - x - 20)
  page.matsCost:SetHeight(30)   -- two lines in a longer language
  page.matsCost:SetJustifyV("TOP")
  page.ask = button(page, L["向工匠询问材料"], 130, function()
    for _, name in ipairs(page.crafters or {}) do
      if ns.Comm.isOnline(name) then
        ns.Comm.askMats(name, form.rid)
        ns.print(string.format(L["已向 %s 询问材料。"], name))
        return
      end
    end
    ns.print(L["会做这个配方的工匠现在都不在线。"])
  end)
  page.ask:SetPoint("TOPLEFT", x, -104)

  local y = -100 - (MAX_MATS / 2) * 22 - 8
  -- each field's caption is shown and hidden with the field
  local captions = {}
  local function row(text, widget, dy)
    local l = label(page, text)
    l:SetPoint("TOPLEFT", x, y + (dy or 0) - 4)
    captions[#captions + 1] = { l, widget }
    widget:SetPoint("TOPLEFT", x + FIELD, y + (dy or 0))
    y = y - 26
    return widget
  end

  page.qty = row(L["数量"], editBox(page, 50))
  page.qty:SetNumeric(true)
  page.qty:SetText("1")
  page.qty:SetScript("OnTextChanged", function(_, user) if user then page:Render() end end)
  -- the crafter's listed price fills the commission until the customer types one
  page.tip = moneyInput(page, 200, function() form.tipAuto = false end)
  page.tip:SetAmount(0)
  -- the boxes are taller than a text box, and their border is drawn inside them
  row(L["佣金"], page.tip)
  page.tip:SetPoint("TOPLEFT", x + FIELD - 5, y + 26 + 5)
  y = y - 4

  page.byMail = check(page, L["付费邮件（工匠做好后到付寄给你）"])
  row(L["交付方式"], page.byMail, 2)
  page.byMeet = check(page, L["见面交易（如附魔）"])
  page.byMeet:SetPoint("TOPLEFT", x + FIELD, y + 2)
  y = y - 26
  local function setDelivery(d)
    form.deliv = d
    page.byMail:SetChecked(d == "M")
    page.byMeet:SetChecked(d == "T")
  end
  page.byMail:SetScript("OnClick", function() setDelivery("M") end)
  page.byMeet:SetScript("OnClick", function() setDelivery("T") end)
  setDelivery("M")

  page.when = row(L["可见面时间"], editBox(page, 300, ns.Codec.MAX_WHEN))
  page.note = row(L["备注"], editBox(page, 300, ns.Codec.MAX_NOTE))

  page.scopes = {}
  local order = { "all", "guild", "one" }
  for i, s in ipairs({ { "all", L["所有人"] }, { "guild", L["同公会"] }, { "one", L["指定工匠"] } }) do
    local c = check(page, s[2])
    c:SetScript("OnClick", function()
      form.scope = s[1]
      form.tipAuto = true
      page:Render()
    end)
    -- each choice starts after the previous one's caption, whatever its language
    if i > 1 then c:SetPoint("LEFT", page.scopes[order[i - 1]].label, "RIGHT", 14, 0) end
    page.scopes[s[1]] = c
  end
  row(L["发给"], page.scopes.all, 2)
  -- any player can be named; the known crafters of the recipe can be picked in turn
  page.crafterName = editBox(page, 150)
  page.crafterName:SetScript("OnTextChanged", function(self, user)
    if not user then return end
    local name = strtrim(self:GetText() or "")
    form.crafter = name ~= "" and ns.normName(name) or nil
    form.tipAuto = true
    page:Render()
  end)
  page.crafterLabel = label(page, L["工匠名字"])
  page.crafterLabel:SetPoint("TOPLEFT", x, y - 4)
  page.crafterName:SetPoint("TOPLEFT", x + FIELD, y)
  local nameY = y
  y = y - 26
  page.crafterPick = button(page, L["选择工匠"], 90, function()
    page.picking = not page.picking
    page:Render()
  end)
  page.crafterPick:SetPoint("LEFT", page.crafterName, "RIGHT", 6, 0)
  page.crafterProfile = button(page, L["档案"], 52, function() UI.profile(form.crafter, ns.Reviews.CRAFTER) end)
  page.crafterProfile:SetPoint("LEFT", page.crafterPick, "RIGHT", 4, 0)
  page.crafterInfo = label(page, "", "GameFontHighlightSmall")
  -- the whole width of the form below the name: three lines in either language
  page.crafterInfo:SetPoint("TOPLEFT", x, y + 2)
  page.crafterInfo:SetWidth(WIDTH - x - 16)
  page.crafterInfo:SetHeight(48)
  page.crafterInfo:SetJustifyV("TOP")
  y = y - 48

  -- the crafters of the chosen recipe, opened from the name box, by price or by rating
  local picker = panel(page, WIDTH - x - 16, 10)
  picker:SetFrameStrata("DIALOG")
  local backing = picker:CreateTexture(nil, "BACKGROUND", nil, -8)
  backing:SetAllPoints()
  backing:SetColorTexture(0.03, 0.03, 0.03, 0.96)
  picker:EnableMouse(true)
  picker:SetPoint("TOPLEFT", page, "TOPLEFT", x - 6, nameY - 24)
  picker:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -10, 10)
  local pickerH = HEIGHT + nameY - 24 - 10
  _G.ForeverOrderSystemCrafterPicker = picker
  local sortLabel = label(picker, L["排序"])
  sortLabel:SetPoint("TOPLEFT", 10, -11)
  picker.byPrice = button(picker, L["最低价格"], 80, function()
    page.sortBy = "price"
    page:Render()
  end)
  picker.byPrice:SetPoint("TOPLEFT", 54, -6)
  picker.byScore = button(picker, L["最高评分"], 80, function()
    page.sortBy = "score"
    page:Render()
  end)
  picker.byScore:SetPoint("LEFT", picker.byPrice, "RIGHT", 4, 0)
  local priceHint = label(picker, L["价格：每件，按你勾的材料"], "GameFontDisableSmall")
  priceHint:SetWordWrap(false)
  picker.close = button(picker, L["收起"], 50, function()
    page.picking = false
    page:Render()
  end)
  picker.close:SetPoint("TOPRIGHT", -8, -6)
  -- between the sort buttons and Close, cut short rather than run under them
  priceHint:SetPoint("LEFT", picker.byScore, "RIGHT", 8, 0)
  priceHint:SetPoint("RIGHT", picker.close, "LEFT", -6, 0)
  picker.list = makeList(picker, WIDTH - x - 32, pickerH - 40)
  picker.list:SetPoint("TOPLEFT", 8, -32)
  picker.list.onSelect = function(item)
    form.crafter, form.tipAuto, page.picking = item.key, true, false
    page.crafterName:SetText(item.key)
    page:Render()
  end
  page.picker = picker

  page.submit = button(page, L["发布订单"], 120, function()
    if not form.rid then return end
    local qty = tonumber(page.qty:GetText()) or 0
    if qty < 1 or qty > 999 then
      ns.print(L["数量应为 1-999。"])
      return
    end
    local mats = ns.Recipes.mats(form.rid)
    local own = {}
    for _, m in ipairs(mats or {}) do
      if form.own[m.id] then own[#own + 1] = m.id end
    end
    local crafter = form.scope == "one" and form.crafter or nil
    if form.scope == "one" and (not crafter or crafter == ns.me()) then
      ns.print(L["请填写工匠的名字（带姓，如“艾琳 铁砧”）。"])
      return
    end
    if crafter and ns.Recipes.crafterKnows(crafter, form.rid) == false then
      ns.print(string.format(L["%s 不会这个配方（根据他同步的配方表），换一位工匠或发给所有人。"], crafter))
      return
    end
    if form.scope == "guild" and not ns.Comm.hasGuild() then
      ns.print(L["你不在公会里，或公会名单还没读到。"])
      return
    end
    local o = ns.Orders.create({
      cust = ns.me(), crafter = crafter, guild = form.scope == "guild", rid = form.rid, qty = qty,
      tip = page.tip:GetAmount(), deliv = form.deliv, own = own,
      digest = ns.Codec.digest(mats),
      when = ns.clip(page.when:GetText(), ns.Codec.MAX_WHEN),
      note = ns.clip(page.note:GetText(), ns.Codec.MAX_NOTE),
    })
    if not ns.Codec.fit(o, ns.Comm.MAX_ORDER, ns.clip) then
      ns.Orders.remove(o.id)
      ns.print(L["订单内容过长，无法发送。"])
      return
    end
    ns.Comm.push(o)
    ns.print(string.format(L["订单已发布：%s×%d"], ns.Recipes.name(o.rid), o.qty))
    if crafter and not ns.Comm.isOnline(crafter) then
      ns.print(L["工匠可能不在线：几秒后若仍未送达，到邮箱点“寄订单邮件”。"])
    end
    form.own = {}
    UI.show(2, o.id)
  end)
  page.submit:SetPoint("TOPLEFT", x + FIELD, y - 6)

  page.list.onSelect = function(item)
    if item.header then
      toggleFold(item.header)
      page.list.selected = form.rid
      page:Render()
      return
    end
    -- a new recipe starts from its own crafters: the cheapest listed one first
    form.rid, form.own, form.tipAuto, form.crafter = item.key, {}, true, nil
    page.picking = false
    page.crafterName:SetText("")
    page:Render()
  end

  -- Whether the customer brings all the reagents of `rid`, and whether none.
  local function ownState(rid)
    local mats = ns.Recipes.mats(rid) or {}
    local owned = 0
    for _, m in ipairs(mats) do
      if form.own[m.id] then owned = owned + 1 end
    end
    return #mats > 0 and owned == #mats, owned == 0
  end

  function page:RenderPicker(rid, names)
    local allOwn, noneOwn = ownState(rid)
    local rows = {}
    for _, name in ipairs(names) do
      local listing = ns.Listings.of(name)
      local offer = ns.Listings.offers(name)[rid]
      local price = offer and ns.Listings.price(name, rid, allOwn, noneOwn) or nil
      local avg, n = ns.Reviews.score(name, ns.Reviews.CRAFTER)
      local priceCol = price and ("|cffffd100" .. ns.money(price) .. "|r")
        or (offer and L["|cffff8040不接这种|r"] or L["|cff808080未报价|r"])
      local scoreCol = avg and ("|cffffd100" .. ns.rating(avg, n) .. "|r") or L["|cff808080暂无评分|r"]
      local status = ns.Comm.isOnline(name) and L["|cff40c040在线|r"] or L["|cff808080离线|r"]
      rows[#rows + 1] = {
        key = name, price = price, avg = avg, n = n,
        left = name .. (ns.Comm.inGuild(name) and L[" |cff40a0ff<公会>|r"] or "")
          .. (listing and listing.unverified and L[" |cffff8040未核实|r"] or ""),
        right = priceCol .. "   " .. scoreCol .. "   " .. status,
      }
    end
    local byScore = self.sortBy == "score"
    table.sort(rows, function(a, b)
      local pa, pb = a.price or math.huge, b.price or math.huge
      local sa, sb = a.avg or -1, b.avg or -1
      if byScore then
        if sa ~= sb then return sa > sb end
        if a.n ~= b.n then return a.n > b.n end
        if pa ~= pb then return pa < pb end
      else
        if pa ~= pb then return pa < pb end
        if sa ~= sb then return sa > sb end
      end
      return a.key < b.key
    end)
    if byScore then
      self.picker.byScore:LockHighlight()
      self.picker.byPrice:UnlockHighlight()
    else
      self.picker.byPrice:LockHighlight()
      self.picker.byScore:UnlockHighlight()
    end
    self.picker.list.selected = form.crafter
    self.picker.list:SetItems(rows)
  end

  function page:Render()
    local index, profOf = ns.Recipes.index()
    local catalog = ns.db.catalog
    local needle = (self.search:GetText() or ""):lower()
    -- every recipe: those in the catalog and those a crafter we know can make
    local all = {}
    for rid in pairs(catalog) do all[rid] = true end
    for rid in pairs(index) do all[rid] = true end
    -- the professions, each with how many of its recipes match the search
    local counts, byProf = {}, {}
    for rid in pairs(all) do
      local prof = catalog[rid] or profOf[rid] or OTHER
      counts[prof] = counts[prof] or 0
      local name = ns.Recipes.name(rid)
      if needle == "" or name:lower():find(needle, 1, true) then
        counts[prof] = counts[prof] + 1
        byProf[prof] = byProf[prof] or {}
        local n = index[rid] and #index[rid] or 0
        local cheapest
        for _, offer in ipairs(ns.Listings.forRecipe(rid)) do
          for _, price in ipairs({ offer.own or math.huge, offer.full or math.huge }) do
            if price < (cheapest or math.huge) then cheapest = price end
          end
        end
        table.insert(byProf[prof], { key = rid, left = name,
          right = (n > 0 and string.format(L["%d 人"], n) or L["|cff808080无人|r"])
            .. (cheapest and ("|cffffd100 " .. goldText(cheapest) .. L["金起|r"]) or "") })
      end
    end
    local profItems = {}
    for prof, n in pairs(counts) do
      profItems[#profItems + 1] = { key = prof, left = prof == OTHER and OTHER or ns.Recipes.profName(prof), right = tostring(n) }
    end
    table.sort(profItems, function(a, b)
      if (a.key == OTHER) ~= (b.key == OTHER) then return b.key == OTHER end
      if a.left ~= b.left then return a.left < b.left end
      return a.key < b.key
    end)
    -- keep the chosen profession; else the first one with a match
    if not counts[self.prof] then self.prof = nil end
    if not self.prof or (needle ~= "" and counts[self.prof] == 0) then
      for _, p in ipairs(profItems) do
        if counts[p.key] > 0 then
          self.prof = p.key
          break
        end
      end
      self.prof = self.prof or (profItems[1] and profItems[1].key)
    end
    self.profs.selected = self.prof
    self.profs:SetItems(profItems)
    self.list:SetItems(grouped(self.prof or OTHER, byProf[self.prof] or {}, needle ~= ""))

    local rid = form.rid
    if rid and not all[rid] then
      rid, form.rid = nil, nil
    end
    -- crafters with a price for this recipe first, cheapest first
    local names = {}
    if rid then
      local seen = {}
      for _, offer in ipairs(ns.Listings.forRecipe(rid)) do
        names[#names + 1], seen[offer.name] = offer.name, true
      end
      for _, name in ipairs(index[rid] or {}) do
        if not seen[name] then names[#names + 1] = name end
      end
    end
    self.crafters = names
    local showForm = rid ~= nil
    for _, w in ipairs({ self.qty, self.tip, self.byMail, self.byMeet, self.when, self.note, self.submit }) do
      w:SetShown(showForm)
    end
    self.ask:Hide()
    for _, w in ipairs({ self.crafterProfile, self.crafterLabel, self.crafterName, self.crafterPick, self.crafterInfo, self.picker }) do w:Hide() end
    for _, c in pairs(self.scopes) do c:Hide() end
    for _, c in ipairs(self.mats) do c:Hide() end
    self.matsCost:Hide()
    for _, c in ipairs(captions) do c[1]:SetShown(showForm) end
    if not showForm then
      self.title:SetText("")
      self.matsHint:SetText(next(all)
        and (L["先选专业，再选配方。“无人”表示还不知道谁会做，可以发给所有人或公会。"] .. "\n\n"
          .. L["|cff808080没看到想要的专业或配方：要等有这个专业的角色打开过专业窗口，再经由在线的插件用户传过来。|r"])
        or L["还没有配方。配方不是插件自带的：装了插件的玩家打开某个专业的窗口时，插件读到这个专业的全部配方，再经由在线的插件用户一个传一个地同步过来。\n\n打开一次你自己的专业窗口，或者等有对应专业的插件用户上线后，配方就会出现。"])
      return
    end
    self.title:SetText(ns.Recipes.name(rid))
    local mats, source = ns.Recipes.mats(rid)
    if mats then
      self.matsHint:SetText(L["材料（每件）。勾选你打算自备的，仅供工匠参考："]
        .. (source == "cache" and L[" |cffaaaaaa（来自工匠的专业窗口）|r"] or ""))
      for i, c in ipairs(self.mats) do
        local m = mats[i]
        if m then
          c.itemID = m.id
          c.label:SetText(ns.reagent(ns.itemName(m.id), m.n))
          c.price:SetText(ns.Prices.text(ns.Prices.get(m.id)))
          c:SetChecked(form.own[m.id] == true)
          c:Show()
        end
      end
      -- below the reagents when a row is free under them
      if #mats <= MAX_MATS - 2 then
        self.matsCost:SetText(costText(rid, mats, form.own))
        self.matsCost:SetPoint("TOPLEFT", x + 4, -104 - math.ceil(#mats / 2) * 22)
        self.matsCost:Show()
      end
    else
      self.matsHint:SetText(L["客户端没有返回这个配方的材料。"])
      self.ask:Show()
    end
    for scope, c in pairs(self.scopes) do
      c:SetShown(true)
      c:SetChecked(scope == form.scope)
    end
    for scope, c in pairs(self.scopes) do c:SetChecked(scope == form.scope) end
    local one = form.scope == "one"
    if one and not form.crafter and names[1] then
      form.crafter = names[1]
      self.crafterName:SetText(form.crafter)
    end
    local knows = one and form.crafter and ns.Recipes.crafterKnows(form.crafter, rid)
    if knows == nil then
      for _, name in ipairs(names) do
        if name == form.crafter then knows = true end
      end
      if not knows then knows = nil end
    end
    self.blocked = one and knows == false
    for _, w in ipairs({ self.crafterLabel, self.crafterName, self.crafterInfo }) do w:SetShown(one) end
    self.crafterPick:SetShown(one and #names > 0)
    self.picker:SetShown(one and self.picking == true and #names > 0)
    if self.picker:IsShown() then self:RenderPicker(rid, names) end
    self.crafterProfile:SetShown(one and form.crafter ~= nil)
    local info = ""
    if one and form.crafter then
      info = (ns.Comm.isOnline(form.crafter) and L["|cff40c040在线|r"] or L["|cff808080离线，订单走邮件|r"])
        .. "  " .. (knows == true and L["会做这个配方"] or knows == false and L["|cffff4040他不会这个配方，不能指定他做|r"]
          or L["|cffff8040不知道他会不会做|r"])
        .. (stars(form.crafter, ns.Reviews.CRAFTER) ~= "" and ("  " .. stars(form.crafter, ns.Reviews.CRAFTER)) or "")
      local listing = ns.Listings.of(form.crafter)
      local offer = ns.Listings.offers(form.crafter)[rid]
      if not offer and knows ~= false then
        info = info .. "\n" .. (listing and L["|cff808080他没有登记这个配方的报价，仍可下单，佣金请自己填或商量|r"]
          or L["|cff808080他没有登记报价，仍可下单，佣金请自己填或商量|r"])
      end
      if offer then
        local allOwn, noneOwn = ownState(rid)
        local price, which = ns.Listings.price(form.crafter, rid, allOwn, noneOwn)
        info = info .. "\n" .. L["报价："] .. priceText(offer) .. (listing.unverified and L[" |cffff8040（未核实）|r"] or "")
        if price then
          local qty = math.max(1, tonumber(self.qty:GetText()) or 1)
          if form.tipAuto ~= false then self.tip:SetAmount(price * qty) end
          if not allOwn and not noneOwn then info = info .. L["\n部分自备：佣金按包料价预填，可自行修改"] end
        else
          info = info .. (which == "own" and L["\n|cffff8040他不接顾客自带材料的单|r"] or L["\n|cffff8040他不接包料的单|r"])
        end
      end
    elseif one then
      info = #names > 0 and string.format(L["已知有 %d 人会做，点“选择工匠”挑选，或直接填名字"], #names)
        or L["还不知道谁会做：直接填名字"]
    end
    self.crafterInfo:SetText(info)
  end
  return page
end

-- Crafters page

local function craftersPage(parent)
  local page = CreateFrame("Frame", nil, parent)
  page:SetAllPoints()
  page.list = makeList(page, LIST_W + 80, HEIGHT - 90)
  page.list:SetPoint("TOPLEFT", 12, -62)

  local x = LIST_W + 106
  local hint = label(page, L["工匠名录来自装了本插件的玩家：公会在线成员会自动联系，其他人按名字添加。对方打开过专业窗口后，你就能看到他会做什么。"], "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", x, -66)
  hint:SetWidth(WIDTH - x - 20)
  page.name = editBox(page, 180)
  page.name:SetPoint("TOPLEFT", x + 6, -130)
  page.add = button(page, L["添加并联系"], 110, function()
    local name = ns.normName(strtrim(page.name:GetText() or ""))
    if not name or name == ns.me() then return end
    ns.world().crafters[name] = ns.world().crafters[name] or { recipes = {}, hash = "", seen = 0 }
    ns.Comm.hello(name)
    page.name:SetText("")
    ns.refresh()
  end)
  page.add:SetPoint("LEFT", page.name, "RIGHT", 8, 0)
  page.sync = button(page, L["重新联系所有人"], 140, function()
    ns.print(string.format(L["已向 %d 人打招呼。"], ns.Comm.helloAll()))
  end)
  page.sync:SetPoint("TOPLEFT", x, -164)
  page.remove = button(page, L["移除选中"], 100, function()
    if page.list.selected then
      ns.world().crafters[page.list.selected] = nil
      page.list.selected = nil
      ns.refresh()
    end
  end)
  page.remove:SetPoint("LEFT", page.sync, "RIGHT", 8, 0)
  page.view = button(page, L["查看档案"], 100, function()
    if page.list.selected then UI.profile(page.list.selected, ns.Reviews.CRAFTER) end
  end)
  page.view:SetPoint("LEFT", page.remove, "RIGHT", 8, 0)
  -- each filter starts after the previous one's caption, whatever its language
  page.onlyOnline = check(page, L["只看在线"])
  page.onlyOnline:SetPoint("TOPLEFT", x, -196)
  page.onlyOnline:SetScript("OnClick", function() page:Render() end)
  page.onlyGuild = check(page, L["只看同公会"])
  page.onlyGuild:SetPoint("LEFT", page.onlyOnline.label, "RIGHT", 14, 0)
  page.onlyGuild:SetScript("OnClick", function() page:Render() end)
  page.onlyListed = check(page, L["只看公共工匠"])
  page.onlyListed:SetPoint("TOPLEFT", x, -220)
  page.onlyListed:SetScript("OnClick", function() page:Render() end)
  page.mine = label(page, "", "GameFontHighlightSmall")
  page.mine:SetPoint("TOPLEFT", x, -250)
  page.mine:SetWidth(WIDTH - x - 20)
  page.services = label(page, "", "GameFontHighlightSmall")
  page.services:SetPoint("TOPLEFT", x, -274)
  page.services:SetWidth(WIDTH - x - 20)
  page.services:SetSpacing(2)
  page.list.onSelect = function() page:Render() end

  function page:Render()
    local items = {}
    local names = {}
    for name in pairs(ns.world().crafters) do names[name] = true end
    for name in pairs(ns.world().listings) do names[name] = true end
    for name in pairs(names) do
      local c = ns.world().crafters[name]
      local listing = ns.world().listings[name]
      local n = 0
      for _ in pairs(c and c.recipes or {}) do n = n + 1 end
      local isOnline, inGuild = ns.Comm.isOnline(name), ns.Comm.inGuild(name)
      local seen = c and c.seen or 0
      local status = isOnline and L["|cff40c040在线|r"]
        or ("|cff808080" .. L["离线"] .. (seen > 0 and (" " .. ns.fmtTime(seen)) or "") .. "|r")
      if (isOnline or not self.onlyOnline:GetChecked()) and (inGuild or not self.onlyGuild:GetChecked())
        and (listing or not self.onlyListed:GetChecked()) then
        local tag = listing and (listing.unverified and L[" |cffff8040[服务·未核实]|r"] or L[" |cffffd100[服务]|r"]) or ""
        items[#items + 1] = {
          key = name, left = name .. (inGuild and L[" |cff40a0ff<公会>|r"] or "") .. tag,
          right = stars(name, ns.Reviews.CRAFTER) .. (n > 0 and ("  " .. string.format(L["%d 个配方"], n)) or "") .. "  " .. status,
        }
      end
    end
    table.sort(items, function(a, b) return a.key < b.key end)
    self.list:SetItems(items)
    local sel = self.list.selected
    local listing = sel and ns.world().listings[sel]
    if listing then
      local lines = { string.format(L["%s 的服务"], sel) .. (listing.note ~= "" and (L["："] .. listing.note) or "") }
      if listing.unverified then
        lines[#lines + 1] = string.format(L["|cffff8040未核实：由 %s 转发，联系上本人后自动核实。|r"], listing.via or "?")
      end
      local rows = {}
      for rid, p in pairs(ns.Listings.offers(sel)) do rows[#rows + 1] = { ns.Recipes.name(rid), p, rid } end
      table.sort(rows, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[3] < b[3]
      end)
      for i, r in ipairs(rows) do
        if i > 12 then
          lines[#lines + 1] = string.format(L["……另有 %d 项"], #rows - 12)
          break
        end
        lines[#lines + 1] = "  " .. r[1] .. "  |cffffd100" .. priceText(r[2]) .. "|r"
      end
      self.services:SetText(table.concat(lines, "\n"))
    else
      self.services:SetText(sel and L["|cff808080这位工匠没有登记服务。|r"] or "")
    end
    local parts = {}
    for prof, list in pairs(ns.char().recipes) do parts[#parts + 1] = ns.Recipes.profName(prof) .. " " .. #list end
    self.mine:SetText(#parts > 0 and (L["我的配方："] .. table.concat(parts, L["，"]))
      or L["我的配方：还没有记录。打开一次专业窗口即可。"])
  end
  return page
end

-- Rating dialog

local rateFrame
function UI.rate(o)
  if not rateFrame then
    local f = window("ForeverOrderSystemRate", 380, 250, L["提交评价"], "DIALOG")
    f:SetPoint("CENTER", 0, 100)
    f.title = label(f, "", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 14, -30)
    f.title:SetWidth(352)
    f.title:SetHeight(64)
    f.title:SetJustifyV("TOP")
    f.scores = {}
    for i = 1, 5 do
      local b = button(f, string.format(L["%d 分"], i), 62, function()
        f.score = i
        f:Paint()
      end)
      b:SetPoint("TOPLEFT", 16 + (i - 1) * 70, -102)
      f.scores[i] = b
    end
    f.text = editBox(f, 340, ns.Reviews.MAX_TEXT)
    f.text:SetPoint("TOPLEFT", 22, -136)
    f.hint = label(f, string.format(L["不评价的订单按 %d 分计入对方的平均分。"], ns.Reviews.DEFAULT_SCORE), "GameFontDisableSmall")
    f.hint:SetPoint("TOPLEFT", 16, -164)
    f.hint:SetWidth(348)
    f.ok = button(f, L["提交评价"], 100, function()
      if not f.score then return end
      if ns.Reviews.rate(f.order, f.score, f.text:GetText()) then ns.Comm.announce() end
      f:Hide()
      ns.refresh()
    end)
    f.ok:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 10)
    f.cancel = button(f, CANCEL, 90, function() f:Hide() end)
    f.cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 10)
    function f:Paint()
      for i, b in ipairs(self.scores) do
        if i == self.score then b:LockHighlight() else b:UnlockHighlight() end
      end
    end
    rateFrame = f
    UI.skin(f)
  end
  local key, role, about = ns.Reviews.slot(o, ns.me())
  local mine = ns.Reviews.get(o)
  if not key or not mine then return end
  rateFrame.order = o
  rateFrame.score = mine.score > 0 and mine.score or nil
  rateFrame.title:SetText(string.format(L["评价 %s（%s）：%s×%d，%s"], about, ns.Reviews.roleName(role),
    ns.Recipes.name(o.rid), o.qty, o.state == "D" and L["已完成"] or L["未完成"]))
  rateFrame.text:SetText(mine.text or "")
  rateFrame:Paint()
  rateFrame:Show()
end

-- A player's profile: the two scores, each with its own tab of reviews. Opened from
-- wherever that player appears (an order, the crafter list, the order form).

local profile

local function buildProfile()
  local w = 470
  local f = window("ForeverOrderSystemProfile", w, 520, L["档案"], "DIALOG")
  f:SetPoint("CENTER", 180, 0)
  f.title = label(f, "", "GameFontNormalLarge")
  f.title:SetPoint("TOPLEFT", 14, -30)
  f.tabs = {}
  for i, role in ipairs({ ns.Reviews.CRAFTER, ns.Reviews.CUSTOMER }) do
    local b = button(f, "", 150, function()
      f.role = role
      f.reviews.selected = nil
      f:Render()
    end)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 156, -58)
    f.tabs[i] = b
  end
  f.score = label(f, "", "GameFontHighlightSmall")
  -- the score and the rule each have room for two lines
  f.score:SetPoint("TOPLEFT", 14, -88)
  f.score:SetWidth(w - 28)
  f.score:SetHeight(30)
  f.score:SetJustifyV("TOP")
  f.rule = label(f, "", "GameFontDisableSmall")
  f.rule:SetPoint("TOPLEFT", 14, -120)
  f.rule:SetWidth(w - 28)
  f.rule:SetHeight(46)
  f.rule:SetJustifyV("TOP")
  f.reviews = makeList(f, w - 24, 208)
  f.reviews:SetPoint("TOPLEFT", 12, -170)
  f.reviews.onSelect = function() f:Render() end
  f.full = label(f, "", "GameFontHighlightSmall")
  f.full:SetPoint("TOPLEFT", f.reviews, "BOTTOMLEFT", 2, -8)
  f.full:SetWidth(w - 28)
  f.full:SetSpacing(3)
  f.votes = {}
  for i, v in ipairs({ { "+", L["赞成这条评价"] }, { "-", L["反对这条评价"] }, { nil, L["撤销表态"] } }) do
    local b = button(f, v[2], 120, function()
      local r = f.current
      if r and ns.Reviews.vote(r.by, r.key, f.name, v[1]) then
        ns.Comm.announce()
        ns.refresh()
      end
    end)
    b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 126, 10)
    f.votes[i] = b
  end

  function f:Render()
    local name, role = self.name, self.role
    local asCrafter = role == ns.Reviews.CRAFTER
    local own = ns.db.chars[name] ~= nil
    self.title:SetText(name .. (own and L["（我）"] or ""))
    for i, tabRole in ipairs({ ns.Reviews.CRAFTER, ns.Reviews.CUSTOMER }) do
      local _, n = ns.Reviews.score(name, tabRole)
      local b = self.tabs[i]
      b:SetText((tabRole == ns.Reviews.CRAFTER and L["工匠评价"] or L["顾客评价"]) .. string.format(L["（%d）"], n))
      if tabRole == role then b:LockHighlight() else b:UnlockHighlight() end
    end
    self.score:SetText(ns.Reviews.line(name, role))
    self.rule:SetText(string.format(asCrafter
      and L["由顾客在订单完成或失败后写下；没评的订单按 %d 分计，标为“默认”。只显示评价人本人发给你的评价。"]
      or L["由工匠在订单完成或失败后写下；没评的订单按 %d 分计，标为“默认”。只显示评价人本人发给你的评价。"],
      ns.Reviews.DEFAULT_SCORE))

    self.current = nil
    local rows = {}
    for _, r in ipairs(ns.Reviews.about(name, role)) do
      local id = r.by .. "|" .. r.key
      rows[#rows + 1] = {
        key = id,
        left = (r.mine and L["|cff40c040我|r "] or "") .. "|cffffd100" .. scoreText(r.score) .. "|r  " .. r.by
          .. (r.text ~= "" and ("  " .. r.text) or ""),
        right = string.format(L["赞成 %d 反对 %d"], r.up, r.down) .. "  " .. date("%m-%d", r.t),
      }
      if id == self.reviews.selected then self.current = r end
    end
    self.reviews:SetItems(rows)
    local r = self.current
    if r then
      self.full:SetText(string.format(L["%s 评 %s：%s\n%s，%s，%s\n%s\n赞成 %d，反对 %d%s"],
        r.by, name, scoreText(r.score), ns.Recipes.name(r.rid or 0), r.result == "D" and L["已完成"] or L["未完成"],
        ns.fmtTime(r.t), r.text ~= "" and r.text or L["（没有文字）"], r.up, r.down,
        r.myVote == "+" and L["，你赞成"] or r.myVote == "-" and L["，你反对"] or ""))
    else
      self.full:SetText(#rows > 0 and L["选一条评价查看全文，并可表示赞成或反对。"]
        or (asCrafter and L["还没有作为工匠收到的评价。"] or L["还没有作为顾客收到的评价。"]))
    end
    local canVote = r ~= nil and not r.mine and not own
    self.votes[1]:SetShown(canVote and r.myVote ~= "+")
    self.votes[2]:SetShown(canVote and r.myVote ~= "-")
    self.votes[3]:SetShown(canVote and r.myVote ~= nil)
  end
  return f
end

-- Our own listing as a public crafter: the recipes we offer and their two prices.

local services

local function buildServices()
  local w, h = 690, 470
  local f = window("ForeverOrderSystemServices", w, h, L["我的服务（公共工匠登记）"], "DIALOG")
  f:SetPoint("CENTER", 120, 0)

  f.on = check(f, L["公开我的服务：其他插件用户能看到我愿意做哪些单、要价多少"])
  f.on:SetPoint("TOPLEFT", 12, -36)
  f.on:SetScript("OnClick", function(self)
    ns.Listings.setOn(self:GetChecked())
    ns.Comm.announce()
    ns.refresh()
  end)
  local noteLabel = label(f, L["说明"])
  noteLabel:SetPoint("TOPLEFT", 16, -70)
  f.note = editBox(f, 420, ns.Listings.MAX_NOTE)
  f.note:SetPoint("TOPLEFT", 60, -66)
  f.note:SetScript("OnTextChanged", function(self, user)
    if user then ns.Listings.setNote(self:GetText()) end
  end)
  local function noteDone(self)
    self:ClearFocus()
    ns.Comm.announce()
  end
  f.note:SetScript("OnEnterPressed", noteDone)
  f.note:SetScript("OnEditFocusLost", function() ns.Comm.announce() end)
  local hint = label(f, L["每个配方可以填两个价，都是每件的价格：顾客自带全部材料时的价，和你包材料时的价。空着或填 0 表示不接这种。只能登记你会做的配方。"], "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", 14, -92)
  hint:SetWidth(w - 28)
  hint:SetHeight(46)   -- room for three lines in a longer language
  hint:SetJustifyV("TOP")

  f.profs = makeList(f, 104, 300)
  f.profs:SetPoint("TOPLEFT", 12, -142)
  f.profs.onSelect = function(item)
    f.prof = item.key
    f:Render()
  end
  f.list = makeList(f, 330, 300)
  f.list:SetPoint("TOPLEFT", f.profs, "TOPRIGHT", 4, 0)
  f.list.onSelect = function(item)
    if item.header then
      toggleFold(item.header)
      f.list.selected = f.picked
    else
      f.picked = item.key
    end
    f:Render()
  end

  local x = 464
  f.recipe = label(f, "", "GameFontNormal")
  f.recipe:SetPoint("TOPLEFT", x, -146)
  f.recipe:SetWidth(w - x - 14)
  local ownLabel = label(f, L["自带材料价"])
  ownLabel:SetPoint("TOPLEFT", x, -176)
  f.own = moneyInput(f, w - x - 14)
  f.own:SetPoint("TOPLEFT", x, -190)
  local fullLabel = label(f, L["包料价"])
  fullLabel:SetPoint("TOPLEFT", x, -230)
  f.full = moneyInput(f, w - x - 14)
  f.full:SetPoint("TOPLEFT", x, -244)
  f.save = button(f, L["保存报价"], 90, function()
    local rid = f.list.selected
    if not rid then return end
    local ok, why = ns.Listings.set(rid, f.own:GetAmount(), f.full:GetAmount())
    if not ok then
      ns.print(listingRefused(why))
      return
    end
    ns.Comm.announce()
    ns.refresh()
  end)
  f.save:SetPoint("TOPLEFT", x, -284)
  f.drop = button(f, L["不接这个"], 90, function()
    if f.list.selected and ns.Listings.set(f.list.selected, nil, nil) then
      f.own:Clear()
      f.full:Clear()
      ns.Comm.announce()
      ns.refresh()
    end
  end)
  f.drop:SetPoint("LEFT", f.save, "RIGHT", 6, 0)
  f.editor = { ownLabel, f.own, fullLabel, f.full, f.save, f.drop }
  f.summary = label(f, "", "GameFontHighlightSmall")
  f.summary:SetPoint("TOPLEFT", x, -320)
  f.summary:SetWidth(w - x - 14)

  function f:Render()
    local mine = ns.Listings.mine()
    self.on:SetChecked(mine.on)
    if self.note:GetText() ~= mine.note then self.note:SetText(mine.note or "") end
    local recipes = ns.char().recipes
    local profItems = {}
    for prof, list in pairs(recipes) do
      local n = 0
      for _, rid in ipairs(list) do
        if mine.items[rid] then n = n + 1 end
      end
      profItems[#profItems + 1] = { key = prof, left = ns.Recipes.profName(prof), right = n > 0 and ("|cffffd100" .. n .. "|r") or "" }
    end
    table.sort(profItems, function(a, b)
      if a.left ~= b.left then return a.left < b.left end
      return a.key < b.key
    end)
    if not recipes[self.prof or ""] then self.prof = profItems[1] and profItems[1].key end
    self.profs.selected = self.prof
    self.profs:SetItems(profItems)
    local items = {}
    for _, rid in ipairs(recipes[self.prof or ""] or {}) do
      local p = mine.items[rid]
      items[#items + 1] = { key = rid, left = ns.Recipes.name(rid), right = p and ("|cffffd100" .. priceText(p) .. "|r") or L["|cff808080未登记|r"] }
    end
    self.list:SetItems(grouped(self.prof or "", items, false))

    local rid = self.picked
    local known = rid and ns.Recipes.known(rid)
    for _, wdg in ipairs(self.editor) do wdg:SetShown(known) end
    self.drop:SetShown(known and mine.items[rid] ~= nil)
    if known then
      self.recipe:SetText(ns.Recipes.name(rid))
      if self.editing ~= rid then
        local p = mine.items[rid] or {}
        showPrice(self.own, p.own)
        showPrice(self.full, p.full)
        self.editing = rid
      end
    else
      self.recipe:SetText(next(recipes) and L["从左边选一个你会做的配方。"] or L["还没有记录你的配方：先打开一次专业窗口。"])
    end
    local n = 0
    for _ in pairs(mine.items) do n = n + 1 end
    self.summary:SetText(string.format(L["已登记 %d 个配方。"], n) .. "\n"
      .. (mine.on and (n > 0 and L["|cff40c040公开中|r：和你联系的插件用户会看到，并转告他们认识的人。"]
        or L["公开中，但还没有登记配方。"]) or L["|cff808080未公开|r：勾选上面的“公开我的服务”后别人才看得到。"]))
  end
  return f
end

function UI.services()
  if not services then
    services = buildServices()
    UI.skin(services)
  end
  services:Show()
  services:Render()
end

-- Opens `name`'s profile on the reviews of one role (the crafter reviews by default).
function UI.profile(name, role)
  if not name or name == "" then return end
  if not profile then
    profile = buildProfile()
    UI.skin(profile)
  end
  if profile.name ~= name then profile.reviews.selected = nil end
  profile.name, profile.role = name, role or profile.role or ns.Reviews.CRAFTER
  profile:Show()
  profile:Render()
end

-- Main window

local TAB_NAMES = { "下单", "我的订单", "待接订单", "已接订单", "工匠" }

-- Orders this character could take now: open, not expired, and either named to us or
-- open to anyone (or our guild).
local function pending(o, me)
  if o.cust == me or o.state ~= "O" or ns.Orders.expired(o) then return false end
  return o.crafter == me or (o.pub ~= 0 and o.crafter == "")
end

-- Orders this character has taken, from accepting them on.
local function taken(o, me) return o.crafter == me and o.state ~= "O" end

local function active(o) return not ns.Orders.ended(o) and not ns.Orders.expired(o) end

-- How many orders on each tab need attention, shown beside the tab's name.
local TAB_COUNTS = {
  [2] = function(o, me) return o.cust == me and active(o) end,
  [TAB_PENDING] = function(o, me) return pending(o, me) and not o._unverified end,
  [TAB_TAKEN] = function(o, me) return taken(o, me) and active(o) end,
}

local function build()
  frame = window("ForeverOrderSystemFrame", WIDTH, HEIGHT,
    L["代工订单"] .. "  |cffaaaaaa" .. ns.VERSION .. "  " .. L["规则集："] .. ns.rulesetName() .. "|r")
  frame:SetPoint("CENTER")
  frame:Hide()

  local mine = button(frame, L["我的档案"], 90, function() UI.profile(ns.me(), ns.Reviews.CRAFTER) end)
  mine:SetPoint("TOPRIGHT", -10, -28)
  local offer = button(frame, L["我的服务"], 90, function() UI.services() end)
  offer:SetPoint("RIGHT", mine, "LEFT", -6, 0)

  -- the game's tabs along the window's foot, as its own windows have them
  for i, name in ipairs(TAB_NAMES) do
    local tab = CreateFrame("Button", "ForeverOrderSystemFrameTab" .. i, frame, "PanelTabButtonTemplate")
    tab:SetID(i)
    tab:SetText(L[name])
    tab:SetScript("OnClick", function() UI.show(i) end)
    if i == 1 then
      tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
    else
      tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", 3, 0)
    end
    tabs[i] = tab
  end
  if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(frame, #TAB_NAMES) end

  pages[1] = newOrderPage(frame)
  pages[2] = orderPage(frame, function(o, me) return o.cust == me end)
  pages[TAB_PENDING] = orderPage(frame, pending,
    L["现在没有可以接的订单。指名给你的订单、公开订单和公会订单会出现在这里。"])
  pages[TAB_TAKEN] = orderPage(frame, taken, L["你还没有接过单。在“待接订单”里接单后，订单会移到这里。"])
  pages[5] = craftersPage(frame)
  UI.skin(frame)
end

-- What the profession window's panel (Professions.lua) builds with and does.
UI.kit = {
  label = label, button = button, check = check, makeList = makeList, moneyInput = moneyInput,
  showPrice = showPrice, listingRefused = listingRefused, priceText = priceText,
}
UI.accept = acceptOrder
UI.TAB_PENDING = TAB_PENDING

function UI.render()
  if profile and profile:IsShown() then profile:Render() end
  if services and services:IsShown() then services:Render() end
  if ns.Professions then ns.Professions.render() end
  if not frame or not frame:IsShown() then return end
  for i, page in ipairs(pages) do page:SetShown(i == current) end
  local me, counts = ns.me(), {}
  for _, o in pairs(ns.Orders.all()) do
    for i, counted in pairs(TAB_COUNTS) do
      if counted(o, me) then counts[i] = (counts[i] or 0) + 1 end
    end
  end
  for i, tab in ipairs(tabs) do
    tab:SetText(L[TAB_NAMES[i]] .. (counts[i] and (" |cffffd100" .. counts[i] .. "|r") or ""))
    if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
  end
  if PanelTemplates_SetTab then PanelTemplates_SetTab(frame, current) end
  pages[current]:Render()
end

function UI.show(tab, selectId)
  if not frame then build() end
  current = tab or current
  if selectId and pages[current].list then pages[current].list.selected = selectId end
  frame:Show()
  UI.render()
end

function UI.toggle()
  if frame and frame:IsShown() then frame:Hide() else UI.show() end
end
