local ADDON, ns = ...
local L = ns.L

local REMIND_BEFORE = 10 * 60

function ns.char()
  local me = ns.me()
  local char = ns.db.chars[me] or {}
  ns.db.chars[me] = char
  char.recipes = char.recipes or {}
  char.orders = char.orders or {}
  char.reviews = char.reviews or {}
  char.reviewVotes = char.reviewVotes or {}
  return char
end

-- Forever has one world per ruleset, and nothing crosses between them: no trade, no mail,
-- no shared Auction House. Crafters, reviews and addon messages are kept apart the same
-- way: each ruleset has its own tables in the saved data and its own message prefix, so a
-- client on another ruleset never even receives ours.
local function rulesetNow()
  local rules = Enum and Enum.GameRule
  if not (C_GameRules and C_GameRules.IsGameRuleActive and type(rules) == "table") then return "Default" end
  local function on(rule) return rule ~= nil and C_GameRules.IsGameRuleActive(rule) == true end
  if on(rules.HardcoreRuleset) then return "Hardcore" end
  local pvp, rp = on(rules.PvPRuleset), on(rules.RPRuleset)
  if pvp and rp then return "RPvP" end
  if pvp then return "PvP" end
  if rp then return "RP" end
  return "PvE"
end

local world

function ns.world() return world end

local RULESET_NAMES = { PvE = "普通", PvP = "对战", RP = "角色扮演", RPvP = "角色扮演对战", Hardcore = "专家", Default = "默认" }

function ns.rulesetName() return L[RULESET_NAMES[ns.ruleset] or RULESET_NAMES.Default] end

-- Points the addon at the current ruleset's data. The game may only say which ruleset
-- this is some time after login, so this runs again whenever the rules change.
local function bind()
  if not ns.db then return end
  local key = rulesetNow()
  if key == ns.ruleset then return end
  ns.ruleset = key
  world = ns.db.rulesets[key] or {}
  ns.db.rulesets[key] = world
  world.crafters = world.crafters or {}
  world.reviews = world.reviews or {}
  world.listings = world.listings or {}
  ns.PREFIX = ns.PREFIX_BASE .. key
  ns.char().ruleset = key
  ns.Comm.init()
  ns.Prices.prune()
  ns.refresh()
end

local function initDB()
  ForeverOrderSystemDB = ForeverOrderSystemDB or {}
  local db = ForeverOrderSystemDB
  db.rulesets = db.rulesets or {}
  db.catalog = db.catalog or {}
  for rid, prof in pairs(db.catalog) do
    if prof == "" then db.catalog[rid] = nil end
  end
  db.mats = db.mats or {}
  db.recipeMeta = db.recipeMeta or {}
  db.categories = db.categories or {}
  db.profNames = db.profNames or {}
  db.folded = db.folded or {}
  db.crafters, db.reviews, db.blocked, db.reports, db.votes = nil, nil, nil, nil, nil
  db.chars = db.chars or {}
  for _, char in pairs(db.chars) do
    if char.recipes then char.recipes[""] = nil end
  end
  ns.db = db
  ns.Orders.init(ns.char().orders)
end

-- Tells both sides shortly before an agreed meeting.
local function remind()
  local me, now = ns.me(), ns.now()
  for _, o in pairs(ns.Orders.all()) do
    if o.state == "A" and o.meet > 0 and (o.cust == me or o.crafter == me)
      and not o._reminded and now >= o.meet - REMIND_BEFORE and now <= o.meet + 3600 then
      o._reminded = true
      ns.notify(string.format(L["约定 %s 见面：%s×%d，对方 %s"], ns.fmtTime(o.meet),
        ns.Recipes.name(o.rid), o.qty, ns.Orders.counterpart(o, me) or "?"))
    end
  end
end

-- What this client answers for the APIs the addon depends on. Printed, and kept in the
-- saved variables so it can be read after the session.
local function diag(arg)
  local out = {}
  local function line(k, v)
    out[#out + 1] = k .. " = " .. tostring(v)
  end
  local function probe(k, fn, ...)
    if type(fn) ~= "function" then return line(k, "missing") end
    local ok, a, b = pcall(fn, ...)
    line(k, ok and (tostring(a) .. (b ~= nil and (", " .. tostring(b)) or "")) or ("error: " .. tostring(a)))
    return ok and a or nil
  end

  line("addon", ns.VERSION)
  probe("build", GetBuildInfo)
  line("project", tostring(WOW_PROJECT_ID) .. " camelot=" .. tostring(WOW_PROJECT_CAMELOT))
  line("me", ns.me())
  line("ruleset", tostring(ns.ruleset) .. " prefix=" .. tostring(ns.PREFIX))
  probe("RegionalUniqueNamesEnabled", RegionalUniqueNamesEnabled)
  probe("faction", UnitFactionGroup, "player")
  probe("guild roster entry 1", GetGuildRosterInfo, 1)
  probe("addon chat restricted", C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted)
  probe("messaging lockdown", C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)

  local T = C_TradeSkillUI
  local ids = probe("GetAllRecipeIDs", T and T.GetAllRecipeIDs)
  local learned, unlearned, firstUnlearned = 0, 0, nil
  if type(ids) == "table" then
    for _, rid in ipairs(ids) do
      local ok, info = pcall(T.GetRecipeInfo, rid)
      if ok and type(info) == "table" and info.learned then
        learned = learned + 1
      else
        unlearned = unlearned + 1
        firstUnlearned = firstUnlearned or rid
      end
    end
    line("modern recipes", #ids .. " (learned " .. learned .. ", unlearned " .. unlearned .. ")")
  end
  probe("classic GetNumTradeSkills", GetNumTradeSkills)
  probe("classic GetTradeSkillLine", GetTradeSkillLine)
  line("classic GetTradeSkillRecipeLink", GetTradeSkillRecipeLink and "present" or "missing")
  probe("craft GetNumCrafts", GetNumCrafts)
  line("craft GetCraftRecipeLink", GetCraftRecipeLink and "present" or "missing")

  local function matsOf(tag, rid)
    if not rid then return line(tag, "no recipe to test") end
    local mats = ns.Recipes.liveMats(rid)
    local parts = {}
    for i, m in ipairs(mats or {}) do parts[i] = m.id .. "*" .. m.n end
    line(tag, rid .. " " .. ns.Recipes.name(rid) .. " -> " .. (mats and table.concat(parts, ",") or "nil"))
  end
  matsOf("schematic of an unlearned recipe", firstUnlearned)
  matsOf("schematic of a learned recipe", ns.Recipes.mine()[1])
  if tonumber(arg) then matsOf("schematic of the given recipe", tonumber(arg)) end
  local catalogSize = 0
  for _ in pairs(ns.db.catalog) do catalogSize = catalogSize + 1 end
  line("catalog", catalogSize .. " recipes, reagents of unlearned readable=" .. tostring(ns.db.schematicWorks))
  line("OpenTradeSkill", T and T.OpenTradeSkill and "present" or "missing")

  for _, name in ipairs({
    "SendMailNameEditBox", "SendMailSubjectEditBox", "SendMailBodyEditBox", "MailEditBox",
    "SendMailCODButton", "SendMailMoney", "MoneyInputFrame_SetCopper", "MailFrameTab_OnClick",
    "MailFrameTab2", "SendMail", "GetInboxText", "ChatFrame_AddMessageEventFilter", "ChatFrameUtil",
    "ChatFrame_SendTell", "GetGuildRosterInfo", "ERR_CHAT_PLAYER_NOT_FOUND_S",
  }) do
    line(name, type(_G[name]))
  end
  local known, online = 0, 0
  for _ in pairs(ns.world().crafters) do known = known + 1 end
  for _ in pairs(ns.Comm.online) do online = online + 1 end
  line("crafters", known .. " known, " .. online .. " peers online")

  ns.db.diag = { at = date("%Y-%m-%d %H:%M:%S"), lines = out }
  -- a technical report for the author, kept out of the chat frame
  ns.print(string.format(L["诊断结果已保存（%d 行），/reload 或下线后写入存档。"], #out))
end

local function slash(msg)
  local cmd, arg = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "" then
    ns.UI.toggle()
  elseif cmd == "diag" then
    diag(arg)
  elseif cmd == "hello" then
    ns.print(string.format(L["已向 %d 人打招呼。"], ns.Comm.helloAll()))
  elseif cmd == "who" and arg ~= "" then
    ns.UI.profile(ns.normName(arg))
  elseif cmd == "open" and tonumber(arg) then
    -- opens a profession by skill line ID, to test browsing one this character lacks
    ns.print("OpenTradeSkill", pcall(C_TradeSkillUI.OpenTradeSkill, tonumber(arg)))
  elseif cmd == "debug" then
    ns.db.debug = not ns.db.debug
    ns.print("debug", tostring(ns.db.debug))
  else
    ns.print(L["/fos 打开窗口；/fos who <名字> 查看某人的评分和评价；/fos hello 重新联系所有人；/fos diag 检查客户端接口"])
  end
end

-- The entry in the minimap's addon menu, named by the .toc.
function ForeverOrderSystem_OnAddonCompartmentClick()
  if ns.db then ns.UI.toggle() end
end

function ForeverOrderSystem_OnAddonCompartmentEnter(_, button)
  local tip = GameTooltip
  if not tip then return end
  tip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  tip:AddLine(L["代工订单"])
  tip:AddLine(L["点击打开窗口；/fos 也可以。"], 1, 1, 1)
  tip:Show()
end

function ForeverOrderSystem_OnAddonCompartmentLeave()
  if GameTooltip then GameTooltip:Hide() end
end

ns.on("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  initDB()
  bind()
  SLASH_FOREVERORDERSYSTEM1, SLASH_FOREVERORDERSYSTEM2 = "/fos", "/foreverorder"
  SlashCmdList.FOREVERORDERSYSTEM = slash
end)

ns.on("GAME_RULES_CHANGED", bind)
ns.on("PLAYER_ENTERING_WORLD", bind)

ns.on("PLAYER_LOGIN", function()
  bind()
  ns.Orders.prune()
  ns.Reviews.prune()
  ns.Listings.prune()
  if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
  ns.after(8, ns.Comm.helloAll)
  C_Timer.NewTicker(60, remind)
  -- keeps the online marks of crafters outside the guild from going stale
  C_Timer.NewTicker(300, function()
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
    ns.Comm.helloAll()
  end)
end)
