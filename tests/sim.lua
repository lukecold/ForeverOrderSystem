-- Run from the repository root: luajit tests/sim.lua
-- Two characters, each with every addon file loaded against a stand-in for the game
-- client, driven only through what a player has: slash commands, clicks, events, mail.
-- The stand-in follows the modern API shapes; it cannot tell whether the real client agrees.

-- the addon's files, in the order the game loads them
local FILES = {}
for line in io.lines("ForeverOrderSystem/ForeverOrderSystem.toc") do
  local file = line:match("^([%w_]+)%.lua%s*$")
  if file then FILES[#FILES + 1] = file end
end

local clock = 0          -- seconds since the simulation began
local timerSeq = 0
local timers = setmetatable({}, { __newindex = function(t, k, v)
  timerSeq = timerSeq + 1
  v.seq = timerSeq
  rawset(t, k, v)
end })
local clients = {}
local mailbox = {}       -- [recipient] = list of { sender, subject, body }

local passed = 0
local function check(cond, what)
  if not cond then error("FAILED: " .. what, 2) end
  passed = passed + 1
end

local function advance(seconds)
  local target = clock + seconds
  while true do
    -- timers due at the same moment run in the order they were set, as in the game
    table.sort(timers, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.seq < b.seq end)
    local t = timers[1]
    if not t or t.at > target then break end
    table.remove(timers, 1)
    clock = t.at
    if not t.cancelled then
      if t.every then
        t.at = clock + t.every
        timers[#timers + 1] = t
      end
      t.fn()
    end
  end
  clock = target
end

-- the professions' names, as the client gives them for a skill line
SKILL_LINES = { [197] = "Tailoring", [185] = "Cooking" }

-- the profession window's categories: Shirts before Bags, as the game orders them
CATEGORIES = { [1] = { name = "Bags", uiOrder = 2 }, [2] = { name = "Shirts", uiOrder = 1 } }

local function newClient(name, opts)
  local c = { name = name, online = true, widgets = {}, chat = {}, eventFrames = {}, filters = {}, mailOpen = false, sent = {} }
  local env = setmetatable({}, { __index = _G })
  c.env = env
  env._G = env

  local function widget(kind, parent)
    local w = { kind = kind, parent = parent, shown = true, text = "", scripts = {} }
    c.widgets[#c.widgets + 1] = w
    return setmetatable(w, { __index = function(_, k)
      if type(k) ~= "string" or not k:match("^%u") then return nil end
      if k:match("^Create") then return function(self) return widget(k, self) end end
      if k == "SetText" then return function(self, s) self.text = tostring(s) end end
      if k == "GetText" then return function(self) return self.text end end
      if k == "SetScript" then return function(self, n, f) self.scripts[n] = f end end
      if k == "HookScript" then
        return function(self, n, f)
          local old = self.scripts[n]
          self.scripts[n] = function(...) if old then old(...) end f(...) end
        end
      end
      if k == "Show" then return function(self) self.shown = true end end
      if k == "Hide" then return function(self) self.shown = false end end
      if k == "SetShown" then return function(self, v) self.shown = v and true or false end end
      if k == "IsShown" then return function(self) return self.shown end end
      if k == "SetPoint" then
        return function(self, point, rel, relPoint, x, y) self.anchor = { point, rel, relPoint, x, y } end
      end
      if k == "IsVisible" then
        return function(self)
          local p = self
          while p do
            if not p.shown then return false end
            p = p.parent
          end
          return true
        end
      end
      if k == "SetChecked" then return function(self, v) self.checked = v and true or false end end
      if k == "GetChecked" then return function(self) return self.checked end end
      if k == "RegisterEvent" then
        return function(self, e)
          c.eventFrames[e] = c.eventFrames[e] or {}
          table.insert(c.eventFrames[e], self)
        end
      end
      if k == "Click" then
        return function(self)
          if self.kind == "CheckButton" then self.checked = not self.checked end
          if self.scripts.OnClick then self.scripts.OnClick(self) end
        end
      end
      return function() end
    end })
  end

  function c.fire(event, ...)
    for _, f in ipairs(c.eventFrames[event] or {}) do
      if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end

  local function visible(w)
    while w do
      if not w.shown then return false end
      w = w.parent
    end
    return true
  end

  local function within(w, root)
    if not root then return true end
    while w do
      if w == root then return true end
      w = w.parent
    end
    return false
  end

  -- A visible button by its exact text, or a visible list row whose text contains it;
  -- only among `root`'s descendants when given.
  function c.find(text, root)
    for _, w in ipairs(c.widgets) do
      if visible(w) and within(w, root) then
        -- a tab shows its count after its name: match it by the name alone
        local name = tostring(w.text or ""):gsub(" |c%x%x%x%x%x%x%x%x%d+|r$", "")
        if name == text and w.scripts.OnClick then return w end
        local caption = rawget(w, "label")
        if caption and caption.text == text and w.scripts.OnClick then return w end
        local left = rawget(w, "left")
        if left and w.scripts.OnClick and left.text:find(text, 1, true) then return w end
      end
    end
    return nil
  end

  -- The left texts of the visible list rows under `root`, top to bottom.
  function c.rows(root)
    local out = {}
    for _, w in ipairs(c.widgets) do
      local left = rawget(w, "left")
      if left and visible(w) and within(w, root) and w.scripts.OnClick then out[#out + 1] = left.text end
    end
    return out
  end

  -- Types into the n-th visible edit box (negative: counted from the last one).
  function c.typeAt(n, new, root)
    local list = {}
    for _, w in ipairs(c.widgets) do
      if w.kind == "EditBox" and visible(w) and within(w, root) then list[#list + 1] = w end
    end
    local w = list[n < 0 and #list + 1 + n or n]
    w.text = new
    if w.scripts.OnTextChanged then w.scripts.OnTextChanged(w, true) end
  end

  -- The texts of the visible edit boxes, in the order they were made.
  function c.boxes(root)
    local out = {}
    for _, w in ipairs(c.widgets) do
      if w.kind == "EditBox" and visible(w) and within(w, root) then out[#out + 1] = w.text end
    end
    return out
  end

  -- True when any visible text on screen contains `text`.
  function c.sees(text)
    for _, w in ipairs(c.widgets) do
      if visible(w) and w.text:find(text, 1, true) then return true end
    end
    return false
  end

  function c.click(text, root)
    local w = c.find(text, root)
    if not w then error(name .. " has no visible button or row '" .. text .. "'", 2) end
    w:Click()
    advance(0.2)
  end

  function c.said(text)
    for _, line in ipairs(c.chat) do
      if line:find(text, 1, true) then return true end
    end
    return false
  end

  function c.slash(msg)
    env.SlashCmdList.FOREVERORDERSYSTEM(msg)
    advance(0.2)
  end

  env.CreateFrame = function(kind, name, parent, template)
    local w = widget(kind, parent)
    if template == "ButtonFrameTemplate" then
      -- its close button (shown as "X" here) and title, as the game's template has them
      w.CloseButton = widget("Button", w)
      w.CloseButton.text = "X"
      w.CloseButton.scripts.OnClick = function() w.shown = false end
      w.Inset = widget("Frame", w)
      local title = widget("FontString", w)
      w.SetTitle = function(_, t) title.text = t end
    end
    if template == "LargeMoneyInputFrameTemplate" then
      -- the gold, silver and copper boxes; their amounts in copper, as the game's mixin has them
      local function box()
        local b = widget("EditBox", w)
        b.HookScript = function(self, n, f)
          local old = self.scripts[n]
          self.scripts[n] = function(...) if old then old(...) end f(...) end
        end
        b.SetAmount = function(self, n) self.text = tostring(n) end
        b.GetAmount = function(self) return tonumber(self.text) or 0 end
        b.Clear = function(self) self.text = "" end
        return b
      end
      w.GoldBox, w.SilverBox, w.CopperBox = box(), box(), box()
      w.SetAmount = function(self, n)
        self.GoldBox:SetAmount(math.floor(n / 10000))
        self.SilverBox:SetAmount(math.floor((n % 10000) / 100))
        self.CopperBox:SetAmount(n % 100)
      end
      w.GetAmount = function(self)
        return self.GoldBox:GetAmount() * 10000 + self.SilverBox:GetAmount() * 100 + self.CopperBox:GetAmount()
      end
      w.Clear = function(self) self.GoldBox:Clear() self.SilverBox:Clear() self.CopperBox:Clear() end
    end
    if name then env[name] = w end
    return w
  end
  env.ButtonFrameTemplate_HidePortrait = function() end
  env.PanelTemplates_SetNumTabs = function() end
  env.PanelTemplates_SetTab = function() end
  env.PanelTemplates_TabResize = function() end
  env.UIParent = widget("Frame")
  env.UISpecialFrames = {}
  env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) c.chat[#c.chat + 1] = s end }
  env.SlashCmdList = {}
  env.OKAY, env.CANCEL = "OK", "Cancel"
  env.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  env.time = function(t) if t then return os.time(t) end return 1800000000 + math.floor(clock) end
  env.date = os.date
  env.GetTime = function() return clock end
  env.GetBuildInfo = function() return "1.60.1", "71346", "Dec 9 2026", 16001 end
  env.WOW_PROJECT_ID, env.WOW_PROJECT_CAMELOT = 99, 99
  local first, surname = name:match("^(%S+) (%S+)$")
  env.UnitName = function() return first, surname end
  env.C_AddOns = { GetAddOnMetadata = function() return "test" end }
  env.C_Timer = {
    After = function(s, fn) timers[#timers + 1] = { at = clock + s, fn = fn } end,
    NewTicker = function(s, fn)
      local t = { at = clock + s, fn = fn, every = s }
      timers[#timers + 1] = t
      return { Cancel = function() t.cancelled = true end }
    end,
  }
  local rules = { Hardcore = { HardcoreRuleset = true }, PvP = { PvPRuleset = true }, PvE = {} }
  env.Enum = { GameRule = { HardcoreRuleset = "HardcoreRuleset", PvPRuleset = "PvPRuleset", RPRuleset = "RPRuleset" } }
  env.C_GameRules = { IsGameRuleActive = function(rule) return rules[opts.ruleset or "PvE"][rule] == true end }
  local skillNames = opts.skillNames or SKILL_LINES
  env.C_SkillInfo = { GetSkillLineInfoByID = function(id) return skillNames[id] and { name = skillNames[id] } end }
  c.invited = {}
  env.C_PartyInfo = { InviteUnit = function(who) table.insert(c.invited, who) end }
  env.GetLocale = function() return opts.locale or "zhCN" end
  env.C_Spell = { GetSpellName = function(id) return "Recipe" .. id end }
  env.C_Item = { GetItemNameByID = function(id) return "Item" .. id end }
  env.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
  env.ChatFrame_AddMessageEventFilter = function(event, fn) c.filters[#c.filters + 1] = fn end

  local function system(msg)
    for _, fn in ipairs(c.filters) do
      if fn(nil, "CHAT_MSG_SYSTEM", msg) then return end
    end
    c.chat[#c.chat + 1] = msg
  end

  c.whispers = {}
  env.C_ChatInfo = {
    SendChatMessage = function(text, chatType, _, target)
      if chatType == "WHISPER" then table.insert(c.whispers, { to = target, text = text }) end
    end,
    RegisterAddonMessagePrefix = function() return true end,
    AreOutgoingAddonChatMessagesRestricted = function() return true end,
    SendAddonMessage = function(prefix, msg, chatType, target)
      assert(chatType == "WHISPER", "only whispers are sent")
      assert(#msg <= 255, "message too long")
      c.sent[#c.sent + 1] = msg
      local peer = clients[target]
      timers[#timers + 1] = { at = clock + 0.05, fn = function()
        if peer and peer.online then
          peer.fire("CHAT_MSG_ADDON", prefix, msg, "WHISPER", name)
        else
          system(string.format(env.ERR_CHAT_PLAYER_NOT_FOUND_S, target))
        end
      end }
      return 0
    end,
  }

  env.GetNumGuildMembers = function() return #(opts.guild or {}) end
  env.GetGuildRosterInfo = function(i)
    local member = opts.guild[i]
    return member, nil, nil, nil, nil, nil, nil, nil, clients[member] and clients[member].online
  end

  local recipes = opts.recipes or {}
  env.C_TradeSkillUI = {
    GetAllRecipeIDs = function()
      local ids = {}
      for id in pairs(recipes) do ids[#ids + 1] = id end
      table.sort(ids)
      return ids
    end,
    GetRecipeInfo = function(id)
      local r = recipes[id]
      return r and { recipeID = id, learned = r.learned, categoryID = r.cat }
    end,
    GetCategoryInfo = function(id) return (opts.categories or CATEGORIES)[id] end,
    GetBaseProfessionInfo = function() return { professionName = opts.profession or "Tailoring", professionID = opts.skillLine or 197 } end,
    GetRecipeSchematic = function(id)
      local r = (opts.schematics or recipes)[id]
      if not r then return { reagentSlotSchematics = {} } end
      local slots = {}
      for i, m in ipairs(r.mats) do
        slots[i] = { reagents = { { itemID = m[1] } }, quantityRequired = m[2] }
      end
      return { recipeID = id, reagentSlotSchematics = slots }
    end,
  }

  -- Mail: the send form, the inbox, and the Send button (c.sendMail).
  local form = {}
  local function field(key)
    return { SetText = function(_, s) form[key] = s end, GetText = function() return form[key] end }
  end
  env.SendMailNameEditBox, env.SendMailSubjectEditBox, env.SendMailBodyEditBox = field("to"), field("subject"), field("body")
  -- as in the stock mail frame, COD cannot be selected before an item is attached
  env.SendMailCODButton = {
    Click = function() if form.attached then form.codOn = true end end,
    GetChecked = function() return form.codOn == true end,
  }
  env.SendMailMoney = {}
  env.MoneyInputFrame_SetCopper = function(_, copper) form.cod = copper end
  env.MailFrameTab_OnClick = function() end
  env.SendMail = function(to, subject, body)
    mailbox[to] = mailbox[to] or {}
    table.insert(mailbox[to], { sender = name, subject = subject, body = body, cod = form.codOn and form.cod or 0 })
  end
  env.hooksecurefunc = function(fname, hook)
    local original = env[fname]
    env[fname] = function(...)
      original(...)
      hook(...)
    end
  end
  env.GetInboxNumItems = function() return #(mailbox[name] or {}) end
  env.GetInboxHeaderInfo = function(i)
    local m = mailbox[name][i]
    return nil, nil, m.sender, m.subject, 0, m.cod
  end
  env.GetInboxText = function(i) return mailbox[name][i].body end

  c.form = form
  function c.attach()
    form.attached = true
    c.fire("MAIL_SEND_INFO_UPDATE")
  end
  -- Types into the visible edit box that currently holds `old`.
  function c.type(old, new, root)
    for _, w in ipairs(c.widgets) do
      if w.kind == "EditBox" and visible(w) and within(w, root) and w.text == old then
        w.text = new
        if w.scripts.OnTextChanged then w.scripts.OnTextChanged(w, true) end
        return
      end
    end
    error(name .. " has no visible edit box holding '" .. old .. "'", 2)
  end
  function c.sendMail()
    env.SendMail(form.to, form.subject, form.body)
    c.fire("MAIL_SEND_SUCCESS")
    for k in pairs(form) do form[k] = nil end
    advance(0.2)
  end
  function c.openMail()
    c.mailOpen = true
    c.fire("MAIL_SHOW")
    c.fire("MAIL_INBOX_UPDATE")
    advance(0.5)
  end
  function c.closeMail()
    c.fire("MAIL_CLOSED")
    advance(0.2)
  end

  env.ForeverOrderSystemDB = opts.db
  local ns = {}
  for _, file in ipairs(FILES) do
    local chunk = assert(loadfile("ForeverOrderSystem/" .. file .. ".lua"))
    setfenv(chunk, env)
    chunk("ForeverOrderSystem", ns)
  end
  c.fire("ADDON_LOADED", "ForeverOrderSystem")
  c.db = env.ForeverOrderSystemDB
  clients[name] = c
  return c
end

local function orderOf(c, rid)
  for _, o in pairs(c.db.chars[c.name].orders) do
    if o.rid == rid then return o end
  end
  return nil
end

-- Ann wants things made; Bo is a tailor who knows recipes 101 and 102, not 103.
local MATS = {
  [101] = { learned = true, cat = 1, mats = { { 2589, 4 }, { 2320, 1 } } },
  [102] = { learned = true, cat = 1, mats = { { 2592, 6 } } },
  [103] = { learned = false, cat = 2, mats = { { 4306, 2 } } },
}
local ann = newClient("Ann Lee", { guild = { "Bo Chen" }, schematics = MATS })
local bo = newClient("Bo Chen", { guild = { "Ann Lee" }, recipes = MATS })

ann.fire("PLAYER_LOGIN")
bo.fire("PLAYER_LOGIN")
bo.fire("TRADE_SKILL_SHOW")
advance(20)

-- Hello and the recipe list
check(bo.said("Tailoring"), "Bo's recipes are recorded when the profession window opens")
local known = ann.db.rulesets.PvE.crafters["Bo Chen"]
check(known and known.recipes[101] and known.recipes[102], "Ann learns what Bo can craft")
check(not known.recipes[103], "an unlearned recipe is not advertised")

-- A targeted order while both are online
ann.slash("")
ann.click("Recipe101")
check(ann.find("Item2589×4") ~= nil, "the form lists the recipe's reagents from the client")
ann.click("Item2589×4")
ann.click("指定工匠")
check(ann.sees("会做这个配方") and ann.sees("在线"), "the known crafter is filled in, with his status")
ann.type("0", "5")
ann.click("发布订单")
advance(1)
local theirs = orderOf(bo, 101)
check(theirs and theirs.cust == "Ann Lee" and theirs.crafter == "Bo Chen", "Bo receives the order")
check(#theirs.own == 1 and theirs.own[1] == 2589, "the own-reagent marks travel with the order")
check(bo.said("向你下单"), "Bo is told about it")

bo.slash("")
bo.click("待接订单")
bo.click("Recipe101")
check(bo.find("待接订单").text:find("1", 1, true), "the open-orders tab counts the order waiting for Bo")
bo.click("接单")
advance(1)
check(orderOf(ann, 101).state == "A", "Ann sees the order accepted")
check(bo.whispers[1] and bo.whispers[1].to == "Ann Lee" and bo.whispers[1].text:find("我接了你的订单：Recipe101×1", 1, true),
  "taking the order whispers the customer in chat at once")
check(bo.find("到付寄出") ~= nil and bo.find("接单") == nil, "the accepted order moves to the taken-orders tab, still selected")
bo.click("一键组队")
check(bo.invited[1] == "Ann Lee", "a taken order offers a one-click party invite to the customer")
bo.click("待接订单")
check(bo.find("Recipe101") == nil and bo.sees("现在没有可以接的订单"), "and is no longer among the open orders")
bo.click("已接订单")
bo.click("Recipe101")
check(ann.said("接了你的订单"), "Ann is told about it")

-- Bo ships by COD mail
bo.openMail()
bo.click("到付寄出")
check(bo.form.to == "Ann Lee" and bo.form.subject:find("[代工订单]", 1, true), "the COD mail is addressed to the customer")
check(orderOf(bo, 101).state == "A", "nothing is shipped until the mail is sent")
check(bo.form.cod == nil, "no amount is written while the form is still in send-money mode")
bo.attach()
check(bo.form.codOn and bo.form.cod == 50000, "attaching the item selects COD for the commission")
bo.sendMail()
check(orderOf(bo, 101).state == "S", "sending the mail marks the order shipped")
bo.closeMail()
ann.openMail()
check(orderOf(ann, 101).state == "S", "Ann learns of the shipment from the mail")
ann.closeMail()
ann.click("我的订单")
ann.click("Recipe101")
ann.click("完成")
advance(1)
check(orderOf(bo, 101).state == "D", "Bo sees the order completed")

-- Ratings: the finished order can be rated by both sides; unrated counts as 4
check(rawget(ann.find("Recipe101"), "right").text:find("待评价", 1, true), "a finished order waits for a rating")
check(ann.sees("工匠分 4.0（1 单，1 单未评按 4 分）"), "before anyone rates, the order counts as 4, and says so")
check(ann.find("工匠评价") == nil and ann.find("顾客评价") == nil, "reviews are not top-level tabs")
ann.click("评价此单")
ann.click("2 分")
ann.type("", "慢了两天")
ann.click("提交评价")
advance(5)
check(ann.find("修改评价") ~= nil, "a rating can be changed later")
check(ann.sees("工匠分 2.0（1 单） · 你评 2.0（1 单）"), "the order shows the crafter's score and our own average of him")

-- Reviews live in a player's profile, opened from the order, with a tab per role
bo.click("对方档案")
check(bo.sees("Ann Lee") and bo.find("顾客评价（1）") ~= nil and bo.find("工匠评价（0）") ~= nil, "Ann's profile has both tabs")
check(bo.find("默认 4 分（未评价）") ~= nil, "from her order it opens on customer reviews: Bo's unrated one, as the default")
bo.click("工匠评价（0）")
check(bo.find("默认 4 分（未评价）") == nil and bo.sees("还没有作为工匠收到的评价"), "her crafter tab is separate, and empty")
bo.click("X", bo.env.ForeverOrderSystemProfile)
check(bo.find("工匠评价（0）") == nil, "the profile closes")
local doneRev = orderOf(ann, 101).rev
ann.openMail()
ann.closeMail()
check(orderOf(ann, 101).state == "D" and orderOf(ann, 101).rev == doneRev, "rereading Bo's old mail changes nothing")

-- An order to a crafter who is offline travels by mail
bo.online = false
advance(1)
ann.click("下单")
ann.click("Recipe102")
ann.click("指定工匠")
ann.click("见面交易（如附魔）")
ann.click("发布订单")
advance(10)
check(orderOf(bo, 102) == nil, "an offline crafter receives nothing by whisper")
check(not ann.said("No player named"), "the not-found system line is kept out of the chat")
ann.openMail()
check(ann.said("对方还没收到"), "the mailbox reminds Ann of the undelivered order")
ann.click("我的订单")
ann.click("Recipe102")
ann.click("寄订单邮件")
check(ann.form.to == "Bo Chen", "the order mail is addressed to the crafter")
ann.sendMail()
ann.closeMail()
check(ann.find("寄订单邮件") == nil, "a mailed order no longer asks to be mailed")

bo.online = true
bo.openMail()
local mailed = orderOf(bo, 102)
check(mailed and mailed.state == "O" and mailed.deliv == "T", "Bo reads the order from the mail")
bo.closeMail()
ann.online = false
bo.click("待接订单")
bo.click("Recipe102")
bo.click("接单")
local prompt = bo.find("OK")
check(prompt ~= nil, "accepting a meeting order asks for a time")
prompt:Click()
advance(10)
check(orderOf(bo, 102).state == "A" and orderOf(bo, 102).meet > 0, "Bo accepts with a meeting time")
check(orderOf(ann, 102).state == "O", "the offline customer has not heard yet")
bo.openMail()
advance(10)
check(bo.find("寄订单邮件") ~= nil, "rereading Ann's old mail does not count as her having the accept")
bo.closeMail()
ann.online = true
ann.slash("hello")
advance(5)
check(orderOf(ann, 102).state == "A", "the accept reaches Ann once she is back online")
check(orderOf(ann, 102).meet == orderOf(bo, 102).meet, "with the agreed time")

-- A hostile player: Mal talks the protocol by hand
local function whisper(to, msg) to.fire("CHAT_MSG_ADDON", "FOS1PvE", msg, "WHISPER", "Mal Ice") end
local learnedMats = bo.db.mats[101].list[1].n
whisper(bo, "M;101;2589*99")
check(bo.db.mats[101].list[1].n == learnedMats, "unasked reagent claims are ignored")
local line = "FOS1;%08x;1;O;%s;%s;0;101;1;0;M;;1800000000;1900000000;0;0;;;0"
whisper(bo, "O;" .. line:format(1, "Ann Lee", "Bo Chen"))
local forged = 0
for _, o in pairs(bo.db.chars["Bo Chen"].orders) do
  if o.id == "00000001" then forged = forged + 1 end
end
check(forged == 0, "an order in someone else's name is refused")
local theirOrder = orderOf(bo, 102)
local forgedCancel = line:format(0, "Ann Lee", "Bo Chen"):gsub("^FOS1;%x+;1;O", "FOS1;" .. theirOrder.id .. ";99;C")
whisper(bo, "O;" .. forgedCancel)
check(orderOf(bo, 102).state == "A", "a stranger cannot cancel someone else's order")
for i = 1, 200 do whisper(bo, "O;" .. line:format(i + 16, "Mal Ice", "Bo Chen")) end
local flood = 0
for _, o in pairs(bo.db.chars["Bo Chen"].orders) do
  if o.cust == "Mal Ice" then flood = flood + 1 end
end
check(flood > 0 and flood <= 8, "one player can only keep a few open orders in our book (" .. flood .. ")")
advance(5)

-- The diagnostics command runs and records what it found
ann.slash("diag 103")
check(ann.db.diag and #ann.db.diag.lines > 10, "diag is saved for later reading")
local sawUnlearned
for _, line in ipairs(ann.db.diag.lines) do
  if line:find("given recipe", 1, true) and line:find("4306*2", 1, true) then sawUnlearned = true end
end
check(sawUnlearned, "diag reports the reagents of a recipe the character has not learned")

-- Another character of the same account is a crafter one can order from, by mail
local cy = newClient("Cy Wu", { guild = { "Ann Lee" }, db = { chars = { ["Di Xu"] = { ruleset = "PvE", recipes = { Tailoring = { 101 } } } } }, schematics = MATS })
cy.fire("PLAYER_LOGIN")
cy.slash("")
cy.click("Recipe101")
cy.click("指定工匠")
check(cy.sees("离线，订单走邮件") and cy.sees("会做这个配方"), "an alt's recipes can be ordered")
cy.click("发布订单")
advance(10)
cy.openMail()
cy.click("我的订单")
cy.click("Recipe101")
cy.click("寄订单邮件")
check(cy.form.to == "Di Xu", "the order to an alt goes by mail")
cy.sendMail()
local di = newClient("Di Xu", { db = cy.db })
di.fire("PLAYER_LOGIN")
di.openMail()
check(orderOf(di, 101) and orderOf(di, 101).cust == "Cy Wu", "the alt reads the order from its own mailbox")

-- A public order outlives its customer's session: Bo passes it on, unverified
local function book(c) return c.db.chars[c.name].orders end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
ann.click("下单")
ann.click("Recipe102")
ann.click("所有人")
ann.click("发布订单")
advance(2)
local public
for _, o in pairs(book(bo)) do
  if o.pub == 1 and o.cust == "Ann Lee" then public = o end
end
check(public and not public._unverified, "Bo holds Ann's public order, from her in person")
ann.online = false
local fay = newClient("Fay Xu", { guild = { "Bo Chen" }, recipes = MATS })
fay.fire("PLAYER_LOGIN")
fay.fire("TRADE_SKILL_SHOW")
advance(20)
local relayed = book(fay)[public.id]
check(relayed and relayed._unverified and relayed._via == "Bo Chen", "Fay gets it from Bo, marked unverified")
fay.slash("")
fay.click("待接订单")
fay.click("Recipe102")
check(fay.find("接单") == nil, "an unverified order cannot be accepted")
check(rawget(fay.find("Recipe102"), "right").text == "未核实", "and is shown as unverified")

-- Mal passes on an order Ann never made, and one claiming a far-off expiry
local now = fay.env.time()
local fake = "FOS1;%s;7;O;Ann Lee;;1;102;1;0;M;;" .. now .. ";%d;0;0;;;0"
fay.fire("CHAT_MSG_ADDON", "FOS1PvE", "F;" .. fake:format("0000beef", now + 3600), "WHISPER", "Mal Ice")
fay.fire("CHAT_MSG_ADDON", "FOS1PvE", "F;" .. fake:format("0000dead", now + 90 * 86400), "WHISPER", "Mal Ice")
check(book(fay)["0000beef"] and book(fay)["0000beef"]._unverified, "a forged relay is held as unverified")
check(book(fay)["0000dead"] == nil, "a relay with an impossible lifetime is dropped")

ann.online = true
fay.slash("hello")
advance(5)
check(book(fay)[public.id] and not book(fay)[public.id]._unverified, "Ann, back online, confirms her real order")
check(book(fay)["0000beef"] == nil, "and disowns the forged one, which is removed")
fay.click("Recipe102")
check(fay.find("接单") ~= nil, "the confirmed order can now be accepted")

-- A third player sees Ann's review of Bo, and can agree or disagree with it
cy.slash("hello")
advance(5)
cy.slash("who Bo Chen")
check(cy.sees("工匠分 2.0（1 单）"), "Cy sees Bo's crafter score from Ann's review")
check(cy.find("慢了两天") ~= nil, "and the review itself")
cy.click("慢了两天")
cy.click("反对这条评价")
advance(5)
ann.slash("who Bo Chen")
local own = ann.find("慢了两天")
check(own and rawget(own, "right").text:find("赞成 0 反对 1", 1, true), "Ann sees that someone disagrees with her review")
ann.click("慢了两天")
check(ann.find("反对这条评价") == nil and ann.find("赞成这条评价") == nil, "nobody votes on their own review")
bo.click("我的档案")
check(bo.sees("Bo Chen（我）") and bo.find("慢了两天") ~= nil, "Bo can read what was written about him")
bo.click("慢了两天")
check(bo.find("反对这条评价") == nil, "but cannot vote on reviews of himself")

-- Reviews are first-hand: Mal cannot hand Cy a review in Ann's name, nor praise himself
local before = cy.db.rulesets.PvE.reviews["Ann Lee"].hash
cy.fire("CHAT_MSG_ADDON", "FOS1PvE", "E;1;2;r;0000beefC;Bo Chen;5;1800000000;101;D;great", "WHISPER", "Mal Ice")
cy.fire("CHAT_MSG_ADDON", "FOS1PvE", "E;2;2;r;0000feedC;Mal Ice;5;1800000000;101;D;the best", "WHISPER", "Mal Ice")
advance(1)
check(cy.db.rulesets.PvE.reviews["Ann Lee"].hash == before, "another player's reviews are untouched by Mal's message")
check(cy.db.rulesets.PvE.reviews["Mal Ice"].list["0000feedC"] == nil, "a review of oneself is not kept")
cy.slash("who Bo Chen")
check(rawget(cy.find("great"), "left").text:find("Mal Ice", 1, true), "Mal's review counts as Mal's own, under his name")

-- A guild order reaches guildmates only (Ann's guild: Bo; Fay is a peer outside it)
ann.click("下单")
ann.click("Recipe101")
ann.click("同公会")
check(not ann.sees("会做这个配方"), "no crafter is asked for a guild order")
ann.click("发布订单")
advance(3)
local function guildOrder(c)
  for _, o in pairs(book(c)) do
    if o.pub == 2 and o.cust == "Ann Lee" then return o end
  end
end
check(guildOrder(bo) ~= nil, "a guildmate receives the guild order")
check(guildOrder(fay) == nil, "a peer outside the guild does not")
fay.fire("CHAT_MSG_ADDON", "FOS1PvE", "O;" .. line:format(8191, "Mal Ice", ""):gsub(";O;Mal Ice;;0;", ";O;Mal Ice;;2;"), "WHISPER", "Mal Ice")
local strays = 0
for _, o in pairs(book(fay)) do
  if o.cust == "Mal Ice" then strays = strays + 1 end
end
check(strays == 0, "a guild order from someone outside our guild is refused")

-- The crafter list shows who is online and can be narrowed to online or guild crafters
ann.click("工匠")
check(rawget(ann.find("Bo Chen"), "right").text:find("在线", 1, true), "an online crafter is marked online")
check(ann.find("Fay Xu") ~= nil, "crafters outside the guild are listed too")
ann.click("只看同公会")
check(ann.find("Bo Chen") ~= nil and ann.find("Fay Xu") == nil, "the guild filter keeps guildmates only")
ann.click("只看同公会")
fay.online = false
ann.slash("hello")
advance(3)
check(rawget(ann.find("Fay Xu"), "right").text:find("离线", 1, true), "a crafter who stops answering is marked offline")
ann.click("只看在线")
check(ann.find("Bo Chen") ~= nil and ann.find("Fay Xu") == nil, "the online filter hides offline crafters")

-- Recipes are grouped by the profession window's categories, in its order, and fold
local function plainRows(c, root)
  local out = {}
  for _, t in ipairs(c.rows(root)) do out[#out + 1] = (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  return out
end
ann.click("下单")
ann.type(ann.boxes()[1], "")
ann.click("Tailoring")
local function tailoringRows()
  local out = {}
  for _, t in ipairs(plainRows(ann)) do
    if t:find("Recipe10", 1, true) or t:find("Shirts", 1, true) or t:find("Bags", 1, true) then out[#out + 1] = t end
  end
  return table.concat(out, ",")
end
check(tailoringRows() == "- Shirts,Recipe103,- Bags,Recipe101,Recipe102", "categories come in the window's order: " .. tailoringRows())
ann.click("- Bags")
check(tailoringRows() == "- Shirts,Recipe103,+ Bags", "a folded category shows its header alone")
ann.type("", "Recipe101")
check(tailoringRows():find("Recipe101", 1, true), "a search shows matches in folded categories")
ann.type("Recipe101", "")
ann.click("+ Bags")
check(tailoringRows() == "- Shirts,Recipe103,- Bags,Recipe101,Recipe102", "and it unfolds again")
bo.click("我的服务")
local boRows = table.concat(plainRows(bo, svc), ",")
check(boRows:find("- Bags,Recipe101,Recipe102", 1, true), "the service list groups recipes the same way")

-- Rulesets are separate worlds: nothing is exchanged with a client on another one,
-- and one account's characters on different rulesets do not share crafters or reviews
local hc = newClient("Hal Core", { guild = { "Ann Lee", "Bo Chen" }, recipes = MATS, ruleset = "Hardcore" })
hc.fire("PLAYER_LOGIN")
hc.fire("TRADE_SKILL_SHOW")
advance(20)
ann.slash("hello")
advance(5)
check(ann.db.rulesets.PvE.crafters["Hal Core"] == nil, "a crafter on another ruleset is not learned of")
check(next(hc.db.rulesets.Hardcore.crafters) == nil and hc.db.rulesets.PvE == nil, "and learns of nobody on ours")
hc.fire("CHAT_MSG_ADDON", "FOS1PvE", "O;" .. line:format(12345, "Mal Ice", "Hal Core"), "WHISPER", "Mal Ice")
check(next(hc.db.chars["Hal Core"].orders) == nil, "an order sent under another ruleset's prefix is ignored")
local alt = newClient("Ann Hard", { db = ann.db, ruleset = "Hardcore", schematics = MATS })
alt.fire("PLAYER_LOGIN")
alt.slash("")
check(alt.sees("规则集：专家"), "the window says which ruleset it is on")
alt.click("工匠")
check(alt.find("Bo Chen") == nil, "a character on another ruleset does not see this account's PvE crafters")
alt.click("下单")
local listed101 = alt.find("Recipe101")
check(listed101 == nil or rawget(listed101, "right").text:find("无人", 1, true),
  "nor can it order from the account's characters on another ruleset")
alt.slash("who Bo Chen")
check(alt.sees("工匠分 暂无"), "and reviews gathered on one ruleset do not show on another")

-- The order form lists recipes by profession
local cook = newClient("Kai Chef", { guild = { "Ann Lee" }, profession = "Cooking", skillLine = 185,
  recipes = { [201] = { learned = true, mats = { { 2672, 1 } } } } })
cook.fire("PLAYER_LOGIN")
cook.fire("TRADE_SKILL_SHOW")
advance(20)
ann.slash("hello")
advance(10)
ann.click("下单")
check(ann.find("Cooking") ~= nil and ann.find("Tailoring") ~= nil, "each profession is listed")
ann.click("Tailoring")
check(ann.find("Recipe101") ~= nil and ann.find("Recipe201") == nil, "a profession shows only its own recipes")
ann.click("Cooking")
check(ann.find("Recipe201") ~= nil and ann.find("Recipe101") == nil, "and switching profession switches the recipes")
ann.type("", "Recipe10")
check(ann.find("Recipe101") ~= nil, "a search moves to a profession that has a match")
check(rawget(ann.find("Cooking"), "right").text == "0", "and shows how many matches each profession has")

-- The catalog: recipes nobody we know can make are listed too, from other users' windows
check(ann.db.catalog[103] == "s197", "a recipe Bo has not learned reaches Ann's catalog from Bo's window, by skill line")
ann.type("Recipe10", "")
ann.click("Tailoring")
local unknown = ann.find("Recipe103")
check(unknown and rawget(unknown, "right").text:find("无人", 1, true), "it is listed with nobody able to make it")
ann.click("Recipe103")
ann.click("指定工匠")
check(ann.sees("还不知道谁会做：直接填名字"), "with nobody known, the form asks for a name")
ann.typeAt(-1, "Zed Q")
check(ann.sees("离线，订单走邮件") and ann.sees("不知道他会不会做"), "a typed name is taken as the crafter")
check(ann.find("Item4306×2") ~= nil, "its reagents still come from the client")
ann.click("所有人")
ann.click("发布订单")
advance(3)
local posted
for _, o in pairs(book(ann)) do
  if o.rid == 103 then posted = o end
end
check(posted and posted.pub == 1, "and it can be posted as a public order")
-- a made-up catalog entry is refused once the client is known to read recipe reagents
ann.fire("CHAT_MSG_ADDON", "FOS1PvE", "C;Tailoring=99999,101", "WHISPER", "Mal Ice")
check(ann.db.catalog[99999] == nil, "a recipe this client knows nothing of is not added")

-- Public crafters: Bo lists what he will make, and at what price
if not bo.find("我的服务") then bo.slash("") end
bo.click("我的服务")
local svc = bo.env.ForeverOrderSystemServices
bo.click("公开我的服务：其他插件用户能看到我愿意做哪些单、要价多少", svc)
bo.type("", "周末全天在线", svc)
bo.click("Tailoring", svc)
bo.click("Recipe101", svc)
-- the boxes: the note, then gold, silver and copper of each price
bo.typeAt(2, "1", svc)
bo.typeAt(5, "3", svc)
bo.click("保存报价", svc)
advance(5)
check(rawget(bo.find("Recipe101", svc), "right").text:find("自带 1金 · 包料 3金", 1, true), "Bo's listing shows both prices")
check(bo.find("Recipe103", svc) == nil, "only recipes Bo knows can be listed")
ann.slash("hello")
advance(10)
local annListing = ann.db.rulesets.PvE.listings["Bo Chen"]
check(annListing and not annListing.unverified and annListing.note == "周末全天在线", "Ann receives Bo's listing from Bo himself")

-- Ordering from a listing fills the commission from the price that fits the reagents
ann.click("下单")
ann.click("Tailoring")
check(rawget(ann.find("Recipe101"), "right").text:find("1金起", 1, true), "the recipe list shows the lowest listed price")
ann.click("Recipe101")
ann.click("指定工匠")
check(ann.sees("报价：自带 1金 · 包料 3金"), "the named crafter's prices are shown")
local boxes = ann.boxes()
local qtyIndex
for i, t in ipairs(boxes) do
  if t == "1" and not qtyIndex then qtyIndex = i end
end
local function tip() return ann.boxes()[qtyIndex + 1] end
check(tip() == "3", "no reagents brought: the full price")
ann.click("Item2589×4")
check(tip() == "3" and ann.sees("部分自备"), "some brought: the full price, with a note")
ann.click("Item2320×1")
check(tip() == "1", "all brought: the price with own reagents")
ann.type("1", "2")
check(tip() == "2", "the commission follows the quantity")

-- The crafter picker lists everyone who can make the recipe, by price or by rating
ann.click("选择工匠")
local picker = ann.env.ForeverOrderSystemCrafterPicker
local rows = ann.rows(picker)
check(#rows >= 2 and rows[1]:find("Bo Chen", 1, true), "by lowest price, the crafter with a price comes first")
check(rawget(ann.find("Bo Chen", picker), "right").text:find("1金", 1, true), "showing the price for the reagents Ann brings")
ann.fire("CHAT_MSG_ADDON", "FOS1PvE", "E;1;1;r;0000aaaaC;Fay Xu;5;" .. ann.env.time() .. ";101;D;great", "WHISPER", "Hal Q")
ann.click("最高评分", picker)
rows = ann.rows(picker)
check(rows[1]:find("Fay Xu", 1, true), "by highest rating, the best-rated crafter comes first")
ann.click("Fay Xu", picker)
check(not picker.shown and ann.boxes()[#ann.boxes()] == "Fay Xu", "picking a row names that crafter and closes the list")
ann.click("选择工匠")
ann.click("Bo Chen", picker)

-- A crafter without a price for the recipe can still be ordered from, with a note
ann.click("Recipe102")
ann.click("指定工匠")
ann.typeAt(-1, "Bo Chen")
check(ann.sees("他没有登记这个配方的报价，仍可下单"), "a recipe without a listed price is noted, not refused")

-- A crafter whose recipe list we have, and who lacks the recipe, cannot be named for it
local before103 = 0
for _, o in pairs(book(ann)) do
  if o.rid == 103 and o.crafter == "Bo Chen" then before103 = before103 + 1 end
end
ann.click("Recipe103")
ann.click("指定工匠")
ann.typeAt(-1, "Bo Chen")
check(ann.sees("他不会这个配方，不能指定他做"), "the form says Bo cannot make it")
ann.click("发布订单")
advance(2)
local after103 = 0
for _, o in pairs(book(ann)) do
  if o.rid == 103 and o.crafter == "Bo Chen" then after103 = after103 + 1 end
end
check(after103 == before103 and ann.said("不会这个配方"), "and the order is not posted")
ann.click("Recipe101")

-- A listing naming a recipe its crafter's own list lacks: that recipe is not offered
local t0 = ann.env.time()
local function fromMal(msg) ann.fire("CHAT_MSG_ADDON", "FOS1PvE", msg, "WHISPER", "Mal Ice") end
fromMal("R;1;1;Tailoring=101")
fromMal("L;1;2;h;" .. t0 .. ";cheap")
fromMal("L;2;2;i;101:5000:9000,103:1:1")
advance(2)
ann.click("Tailoring")
check(not rawget(ann.find("Recipe103"), "right").text:find("金起", 1, true), "a recipe the crafter cannot make shows no price")
ann.click("Recipe101")
ann.click("指定工匠")
ann.click("选择工匠")
check(ann.find("Mal Ice", picker) ~= nil, "his real offer is listed")
ann.click("收起", picker)
ann.click("Recipe103")
ann.click("指定工匠")
ann.typeAt(-1, "Mal Ice")
check(ann.sees("他不会这个配方") and not ann.sees("报价："), "and naming him for it is refused, with no price shown")
ann.click("Recipe101")

-- A listing reaches players who have never met Bo, marked unverified until they do
bo.online = false
local gus = newClient("Gus Lin", { guild = { "Ann Lee" } })
gus.fire("PLAYER_LOGIN")
advance(20)
local relayedListing = gus.db.rulesets.PvE.listings["Bo Chen"]
check(relayedListing and relayedListing.unverified and relayedListing.via == "Ann Lee", "Gus gets Bo's listing from Ann, unverified")
gus.slash("")
gus.click("工匠")
check(gus.find("[服务·未核实]") ~= nil, "the crafter list marks it unverified")
gus.click("只看公共工匠")
check(gus.find("Bo Chen") ~= nil and gus.find("Ann Lee") == nil, "and can show public crafters only")
bo.online = true
gus.slash("hello")
advance(10)
check(not gus.db.rulesets.PvE.listings["Bo Chen"].unverified, "reaching Bo verifies his listing")
gus.fire("CHAT_MSG_ADDON", "FOS1PvE", "LF;Bo Chen;" .. (gus.env.time() + 60) .. ";cheap;101:1:1", "WHISPER", "Mal Ice")
check(gus.db.rulesets.PvE.listings["Bo Chen"].items[101].full == 30000, "a passed-on listing never replaces Bo's own")

-- Withdrawing the listing reaches the players Bo is in touch with
bo.click("公开我的服务：其他插件用户能看到我愿意做哪些单、要价多少", svc)
advance(10)
check(ann.db.rulesets.PvE.listings["Bo Chen"] == nil, "a withdrawn listing disappears")

-- The panel beside the game's profession window: Bo lists prices and takes orders there
local pf = bo.env.CreateFrame("Frame")
pf.CraftingPage = bo.env.CreateFrame("Frame", nil, pf)
pf.CraftingPage.SchematicForm = { currentRecipeInfo = { recipeID = 101 } }
bo.env.ProfessionsFrame = pf
bo.fire("ADDON_LOADED", "Blizzard_Professions")
advance(1)
local side = bo.env.ForeverOrderSystemProfessionPanel
check(side and side.shown and rawget(side, "recipe").text == "Recipe101", "the panel shows beside Bo's profession window, on the selected recipe")
bo.click("X", side)
bo.fire("TRADE_SKILL_LIST_UPDATE")
advance(1)
check(not side.shown, "closed, the panel stays shut while Bo keeps using the profession window")
pf.shown = false
pf.scripts.OnHide(pf)
pf.shown = true
bo.fire("TRADE_SKILL_LIST_UPDATE")
advance(1)
check(side.shown, "and comes back the next time he opens it")
-- gold, silver and copper of the price with the customer's reagents, then of the full price
bo.typeAt(1, "2", side)
bo.typeAt(2, "50", side)
bo.typeAt(4, "200000", side)
bo.click("保存报价", side)
check(bo.said("价格不能超过") and bo.db.chars["Bo Chen"].listing.items[101].full == 30000,
  "a price above what other players accept is refused")
bo.typeAt(4, "4", side)
bo.click("保存报价", side)
if not bo.db.chars["Bo Chen"].listing.on then bo.click("公开我的服务", side) end
advance(10)
local listed = bo.db.chars["Bo Chen"].listing.items[101]
check(listed.own == 25000 and listed.full == 40000, "gold and silver saved from the panel go into Bo's listing")
ann.slash("hello")
advance(10)
local annSees = ann.db.rulesets.PvE.listings["Bo Chen"]
check(annSees and annSees.items[101] and annSees.items[101].full == 40000, "and reach Ann")
local takenBefore = 0
for _, o in pairs(book(bo)) do
  if o.rid == 101 and o.state == "A" then takenBefore = takenBefore + 1 end
end
ann.click("下单")
ann.click("Tailoring")
ann.click("Recipe101")
ann.click("指定工匠")
ann.typeAt(-1, "Bo Chen")
ann.click("付费邮件（工匠做好后到付寄给你）")
ann.click("发布订单")
advance(5)
check(side.shown and bo.find("Ann Lee", side) ~= nil, "Ann's order for the recipe is listed in the panel")
bo.click("Ann Lee", side)
bo.click("接单", side)
advance(3)
local takenAfter = 0
for _, o in pairs(book(bo)) do
  if o.rid == 101 and o.state == "A" then takenAfter = takenAfter + 1 end
end
check(takenAfter == takenBefore + 1, "and taken from it")
bo.env.C_TradeSkillUI.IsTradeSkillLinked = function() return true end
bo.fire("TRADE_SKILL_LIST_UPDATE")
advance(1)
check(not side.shown, "the panel hides on another player's linked profession")
bo.env.C_TradeSkillUI.IsTradeSkillLinked = nil

-- A Chinese client syncs with an English one: each shows its own language only
local zh = newClient("Zhu Li", { guild = { "Eve Ray" }, recipes = MATS, profession = "裁缝",
  skillNames = { [197] = "裁缝" }, categories = { [1] = { name = "背包", uiOrder = 2 }, [2] = { name = "衬衣", uiOrder = 1 } } })
local en = newClient("Eve Ray", { guild = { "Zhu Li" }, locale = "enUS", skillNames = { [197] = "Tailoring" },
  categories = { [1] = { name = "Bags", uiOrder = 2 }, [2] = { name = "Shirts", uiOrder = 1 } } })
zh.fire("PLAYER_LOGIN")
en.fire("PLAYER_LOGIN")
zh.fire("TRADE_SKILL_SHOW")
advance(30)
en.slash("")
check(en.find("Tailoring") ~= nil and en.find("裁缝") == nil, "the English client names the profession in English")
en.click("Tailoring")
local shown = {}
for _, w in ipairs(en.widgets) do
  local t = rawget(w, "text")
  if type(t) == "string" and t ~= "" then
    local visible, p = true, w
    while p do
      if not p.shown then visible = false end
      p = p.parent
    end
    if visible then shown[#shown + 1] = t end
  end
end
local all = table.concat(shown, " ")
check(all:find("Shirts", 1, true) and all:find("Bags", 1, true), "its categories have English names")
check(not all:find("[\228-\233][\128-\191][\128-\191]"), "and no Chinese shows anywhere: " .. all:sub(1, 120))

-- A client in another language shows the addon in English, and passes on none of its own
-- names: the English player keeps naming things from its own client
local de = newClient("Dirk Vogt", { guild = { "Eve Ray" }, locale = "deDE", recipes = MATS, profession = "Schneiderei",
  skillNames = { [197] = "Schneiderei" }, categories = { [1] = { name = "Taschen", uiOrder = 2 }, [2] = { name = "Hemden", uiOrder = 1 } } })
de.fire("PLAYER_LOGIN")
de.fire("TRADE_SKILL_SHOW")
advance(30)
de.slash("")
check(de.find("New order") ~= nil and de.find("下单") == nil, "a German client shows the addon in English")
de.sent = {}
de.fire("CHAT_MSG_ADDON", "FOS1PvE", "QC", "WHISPER", "Eve Ray")
advance(10)
local deSent = table.concat(de.sent, "\n")
check(deSent:find("C;s197~=", 1, true) and deSent:find("CK;", 1, true), "it sends its catalog and categories by key")
check(not deSent:find("Schneiderei", 1, true) and not deSent:find("Taschen", 1, true), "with none of its German names")
local enNames = {}
for _, c in pairs(en.db.categories) do enNames[#enNames + 1] = c.n or "" end
check(en.db.profNames.s197 ~= "Schneiderei" and not table.concat(enNames, ","):find("Taschen", 1, true),
  "the English client gets no German names from it: " .. table.concat(enNames, ","))
-- an older version still passes them on: a name in another script stays out, an English
-- one is kept, punctuation and accents included
local function categoryAt(c, key, name, from)
  c.fire("CHAT_MSG_ADDON", "FOS1PvE", "CK;" .. key .. ";4;" .. name, "WHISPER", from)
  return c.db.categories[key] and c.db.categories[key].n
end
for key, name in pairs({ c80 = "Сумки", c81 = "가방", c82 = "背包", c83 = "かばん", c84 = "Τσάντες", c85 = "حقائب" }) do
  check(categoryAt(en, key, name, "Dirk Vogt") == nil, "the English client keeps out a category named " .. name)
end
for key, name in pairs({ c90 = "Enchant – Weapon", c91 = "Kel’Thuzad’s Gear", c92 = "Café Recipes", c93 = "Bags & Boxes" }) do
  check(categoryAt(en, key, name, "Zhu Li") == name, "the English client keeps an English category named " .. name)
end
check(categoryAt(zh, "c94", "背包（大）", "Eve Ray") == "背包（大）", "the Chinese client keeps a Chinese name")
check(categoryAt(zh, "c95", "Bags", "Eve Ray") == nil, "and keeps out an English one")

-- A new user with no recipes yet is told where they come from
local ivy = newClient("Ivy Ma", {})
ivy.fire("ADDON_LOADED", "ForeverOrderSystem")
ivy.fire("PLAYER_LOGIN")
ivy.slash("")
ivy.click("下单")
check(ivy.sees("配方不是插件自带的") and ivy.sees("经由在线的插件用户"), "an empty order list explains how recipes arrive")

-- Reference prices on the order form: what the player saw at the Auction House, Daylight
-- UI's remembered prices and Auctionator's scan, the freshest of them, aged after an hour
local kai = newClient("Kai Fu", { recipes = MATS })
kai.env.C_AuctionHouse = {
  GetNumCommoditySearchResults = function() return 2 end,
  GetCommoditySearchResultInfo = function(itemID, i) return { itemID = itemID, unitPrice = i == 1 and 50 or 35 } end,
}
kai.env.DaylightUI = { AuctionPrices = { Item = function(itemID)
  if itemID == 2320 then return 120, kai.env.time() - 7200 end
end } }
kai.env.Auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(_, itemID) if itemID == 2592 or itemID == 2320 then return 900 end end,
  GetAuctionAgeByItemID = function(_, itemID) if itemID == 2592 or itemID == 2320 then return 3 end end,
} } }
kai.fire("ADDON_LOADED", "ForeverOrderSystem")
kai.fire("PLAYER_LOGIN")
kai.fire("TRADE_SKILL_SHOW")
advance(30)
kai.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check(kai.db.rulesets.PvE.prices[2589].p == 35, "a search at the Auction House keeps its lowest unit price")
kai.slash("")
kai.click("下单")
kai.click("Tailoring")
kai.click("Recipe101")
check(kai.sees("35铜") and not kai.sees("35铜|r |cff808080"), "a price seen just now shows without an age")
check(kai.sees("1银 20铜|r |cff8080802 小时前"), "Daylight UI's newer price beats Auctionator's older one, with its age")
check(kai.sees("材料每件约 2银 60铜"), "the reagents' cost adds up per item")
advance(2 * 3600)
kai.click("Recipe102")
kai.click("Recipe101")
check(kai.sees("35铜|r |cff8080802 小时前"), "after an hour, the player's own sighting shows its age too")
kai.click("Recipe102")
check(kai.sees("9银|r |cff8080803 天前"), "Auctionator's price shows the days since its scan")

-- Recipes an older client relayed under a profession's name, without categories, take
-- their key and categories from a player who sends that profession's window
local gil = newClient("Gil Wen", { skillNames = { [197] = "裁缝" }, db = { catalog = { [101] = "裁缝", [102] = "裁缝" } } })
gil.fire("ADDON_LOADED", "ForeverOrderSystem")
gil.fire("PLAYER_LOGIN")
local function toGil(msg) gil.fire("CHAT_MSG_ADDON", "FOS1PvE", msg, "WHISPER", "Zhu Li") end
toGil("C;裁缝=103")
check(gil.db.catalog[103] == "裁缝", "a profession known only by name stays under its name")
toGil("C;s197~裁缝=101:1:2,102:1:3")
toGil("CK;1;2;背包")
check(gil.db.catalog[101] == "s197" and gil.db.catalog[103] == "s197", "recipes under the old name move to the key")
check(gil.db.recipeMeta[101] and gil.db.recipeMeta[101].c == "1", "and take the categories that came with it")
toGil("C;裁缝=104")
check(gil.db.catalog[104] == nil or gil.db.catalog[104] == "s197", "a recipe sent by name later is filed under the key")
gil.slash("")
gil.click("下单")
gil.click("裁缝")
check(gil.find("- 背包") ~= nil, "and the order list groups them under the category")

-- A recipe no profession window listed takes its category from the client, when the
-- client tells it; that guess stays local and is not passed on
local hu = newClient("Hu Yan", { recipes = MATS, db = { catalog = { [101] = "s197", [102] = "s197", [103] = "s197" } } })
hu.fire("ADDON_LOADED", "ForeverOrderSystem")
hu.fire("PLAYER_LOGIN")
hu.slash("")
hu.click("下单")
hu.click("Tailoring")
local huRows = {}
for _, t in ipairs(plainRows(hu)) do
  if t:find("Recipe10", 1, true) or t:find("Shirts", 1, true) or t:find("Bags", 1, true) then huRows[#huRows + 1] = t end
end
check(table.concat(huRows, ",") == "- Shirts,Recipe103,- Bags,Recipe101,Recipe102",
  "the client's categories group the list: " .. table.concat(huRows, ","))
check(hu.db.recipeMeta[101] == nil, "and are not kept as if a profession window had said so")

-- With Daylight UI: its profession window carries the pane, and the game's window, parked
-- out of sight but still open, gets no panel of its own
local dee = newClient("Dee Sun", { recipes = MATS })
local deeWindow = dee.env.CreateFrame("Frame")
local deePane, deeEvents = nil, {}
dee.env.DaylightUI = { API = { major = 1, For = function()
  return {
    RegisterSkin = function() end,
    AttachCraftPane = function(width)
      deePane = dee.env.CreateFrame("Frame", nil, deeWindow)
      return deePane
    end,
    On = function(event, fn) deeEvents[event] = fn end,
  }
end } }
dee.fire("ADDON_LOADED", "ForeverOrderSystem")
dee.fire("PLAYER_LOGIN")
local parking = dee.env.CreateFrame("Frame")
local game = dee.env.CreateFrame("Frame", nil, parking)
game.CraftingPage = dee.env.CreateFrame("Frame", nil, game)
game.CraftingPage.SchematicForm = { currentRecipeInfo = { recipeID = 101 } }
dee.env.ProfessionsFrame = game
dee.fire("ADDON_LOADED", "Blizzard_Professions")
deeEvents.CraftRecipeSelected(101)
deeEvents.CraftShown()
local deePanel = dee.env.ForeverOrderSystemProfessionPanel
check(deePane and rawget(deePane, "recipe").text == "Recipe101", "Daylight UI's profession window shows the pane, on its recipe")
check(not deePanel.shown, "and the game's window gets no panel while Daylight UI's is open")
parking.shown = false
deeWindow.shown = false
deeEvents.CraftHidden()
check(not deePanel.shown, "nor while the game's window is parked out of sight")
parking.shown = true
deeEvents.CraftHidden()
check(deePanel.shown, "the game's window in sight, without Daylight UI's, has the panel")
check(deePanel.anchor[2] == game and deePanel.anchor[4] == 44, "beside the game's window, past its profession tabs")

-- Glowey's Recipes' own window, the game's kept open behind it: the panel sits beside that one
local gloweyWindow = dee.env.CreateFrame("Frame")
gloweyWindow.shown = false
dee.env.DaylightRecipesWindow = gloweyWindow
dee.fire("TRADE_SKILL_LIST_UPDATE")
gloweyWindow.shown = true
gloweyWindow.scripts.OnShow(gloweyWindow)
check(deePanel.shown and deePanel.anchor[2] == gloweyWindow, "Glowey's Recipes' window, once shown, has the panel beside it")
-- dragged, it stays where the player put it, relative to that window
local function at(f, left, top, right) f.GetLeft = function() return left end f.GetTop = function() return top end
  f.GetRight = function() return right end f.GetEffectiveScale = function() return 1 end end
at(gloweyWindow, 100, 700, 800)
at(deePanel, 900, 650, 1180)
deePanel.scripts.OnDragStop(deePanel)
check(deePanel.anchor[2] == gloweyWindow and deePanel.anchor[4] == 100 and deePanel.anchor[5] == -50,
  "a dragged panel keeps its spot as an offset from the window")
dee.fire("TRADE_SKILL_LIST_UPDATE")
check(deePanel.anchor[4] == 100 and deePanel.anchor[5] == -50, "and stays there as the window updates")
at(deePanel, 810, 705, 1090)
deePanel.scripts.OnDragStop(deePanel)
check(deePanel.anchor[4] == 8 and deePanel.anchor[5] == 0, "dropped near where it starts, it snaps back beside the window")
gloweyWindow.shown = false
gloweyWindow.scripts.OnHide(gloweyWindow)
check(deePanel.anchor[2] == game, "with Glowey's Recipes' window closed, it goes back beside the game's")

print(passed .. " checks passed")
