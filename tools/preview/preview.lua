-- Renders the addon's own UI code, run against a stand-in for the game client, as JSON:
-- every visible widget with its position on a 1280x800 screen. Used by server.py.
-- Run from the repository root: luajit tools/preview/preview.lua [actions-file]
-- An actions file replays what the viewer did, one per line:
--   click <id> | text <id> <value> | wheel <id> <delta>

-- the addon's files, in the order the game loads them
local FILES = {}
for line in io.lines("ForeverOrderSystem/ForeverOrderSystem.toc") do
  local file = line:match("^([%w_]+)%.lua%s*$")
  if file then FILES[#FILES + 1] = file end
end
local SCREEN_W, SCREEN_H = 1280, 800
local NOW = 1796900000

local fixture = assert(loadfile("tools/preview/fixture.lua"))()

-- Widgets ----------------------------------------------------------------------------

local widgets = {}
local clock = 0
local timerSeq = 0
local timers = setmetatable({}, { __newindex = function(t, k, v)
  timerSeq = timerSeq + 1
  v.seq = timerSeq
  rawset(t, k, v)
end })

local FONT = {
  GameFontNormalSmall = { 12, "gold" }, GameFontHighlightSmall = { 12, "white" },
  GameFontDisableSmall = { 12, "gray" }, GameFontNormal = { 14, "gold" },
  GameFontNormalLarge = { 17, "gold" }, GameFontHighlight = { 14, "white" },
}

local TEMPLATE_KIND = {
  UIPanelButtonTemplate = "button", InputBoxTemplate = "edit", UICheckButtonTemplate = "check",
  UIPanelCloseButton = "close", BackdropTemplate = "frame", ButtonFrameTemplate = "frame",
  InsetFrameTemplate = "frame", PanelTabButtonTemplate = "tab",
}

local W = {}
W.__index = function(self, k)
  local m = W[k]
  if m then return m end
  if type(k) == "string" and k:match("^%u") then return function() end end
  return nil
end

local function new(kind, parent, extra)
  local w = setmetatable({
    id = #widgets + 1, kind = kind, parent = parent, shown = true, text = "",
    scripts = {}, points = {}, children = {},
  }, W)
  for k, v in pairs(extra or {}) do w[k] = v end
  if parent then table.insert(parent.children, w) end
  widgets[#widgets + 1] = w
  return w
end

function W:SetPoint(point, a, b, c, d)
  local rel, relPoint, x, y
  if type(a) == "number" or a == nil then
    rel, relPoint, x, y = nil, point, a or 0, b or 0
  elseif type(a) == "string" then
    rel, relPoint, x, y = _G[a], b or point, c or 0, d or 0
  else
    rel = a
    if type(b) == "string" then relPoint, x, y = b, c or 0, d or 0 else relPoint, x, y = point, b or 0, c or 0 end
  end
  for i, p in ipairs(self.points) do
    if p.point == point then table.remove(self.points, i) break end
  end
  table.insert(self.points, { point = point, rel = rel or self.parent, relPoint = relPoint, x = x, y = y })
end
function W:ClearAllPoints() self.points = {} end
function W:SetAllPoints(rel)
  rel = rel or self.parent
  self.points = {
    { point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
    { point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
  }
end
function W:SetSize(w, h) self.w, self.h = w, h end
function W:SetWidth(w) self.w = w end
function W:SetHeight(h) self.h = h end
function W:SetText(s) self.text = s == nil and "" or tostring(s) end
function W:GetText() return self.text end
function W:SetScript(name, fn) self.scripts[name] = fn end
function W:GetScript(name) return self.scripts[name] end
function W:HookScript(name, fn)
  local old = self.scripts[name]
  self.scripts[name] = function(...) if old then old(...) end fn(...) end
end
function W:Show() self.shown = true end
function W:Hide() self.shown = false end
function W:SetShown(v) self.shown = v and true or false end
function W:IsShown() return self.shown end
function W:IsVisible()
  local w = self
  while w do
    if not w.shown then return false end
    w = w.parent
  end
  return true
end
function W:SetChecked(v) self.checked = v and true or false end
function W:SetID(id) self.wid = id end
function W:GetID() return self.wid end
function W:GetChecked() return self.checked end
function W:LockHighlight() self.locked = true end
function W:UnlockHighlight() self.locked = false end
function W:SetFrameStrata(s) self.strata = s end
function W:SetBackdropColor(r, g, b, a) self.bg = { r, g, b, a or 1 } end
function W:SetBackdropBorderColor(r, g, b, a) self.border = { r, g, b, a or 1 } end
function W:SetBackdrop(b) self.backdrop = b ~= nil end
function W:SetColorTexture(r, g, b, a) self.color = { r, g, b, a or 1 } end
function W:SetJustifyH(j) self.justifyH = j end
function W:SetJustifyV(j) self.justifyV = j end
function W:SetSpacing(s) self.spacing = s end
function W:SetWordWrap(v) self.wrap = v end
function W:SetNumeric(v) self.numeric = v end
function W:SetMaxBytes(n) self.maxBytes = n end
function W:RegisterEvent(e)
  _G.__events[e] = _G.__events[e] or {}
  table.insert(_G.__events[e], self)
end
function W:CreateFontString(_, _, font)
  local f = FONT[font] or FONT.GameFontNormalSmall
  return new("text", self, { size = f[1], color = f[2], wrap = true })
end
function W:CreateTexture() return new("texture", self) end
function W:SetHighlightTexture() self.hoverable = true end
function W:Click()
  if self.kind == "check" then self.checked = not self.checked end
  if self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end
end
function W:GetWidth() local r = _G.__rect(self) return r.w end
function W:GetHeight() local r = _G.__rect(self) return r.h end
function W:StartMoving() end
function W:StopMovingOrSizing() end

-- Environment ------------------------------------------------------------------------

local env = setmetatable({}, { __index = _G })
env._G = env
_G.__events = {}
local function fire(event, ...)
  for _, f in ipairs(_G.__events[event] or {}) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end

env.UIParent = new("frame", nil, { w = SCREEN_W, h = SCREEN_H, root = true })
env.CreateFrame = function(_, name, parent, template)
  local kind = TEMPLATE_KIND[template] or "frame"
  local w = new(kind, parent or env.UIParent)
  if template == "ButtonFrameTemplate" then
    -- the game's window: its art, a title bar with the title centred, a close button
    w.chrome = "window"
    w.CloseButton = new("close", w, { w = 24, h = 24 })
    w.CloseButton:SetPoint("TOPRIGHT", -2, -2)
    w.CloseButton.scripts.OnClick = function() w.shown = false end
    w.Inset = new("frame", w, { chrome = "inset" })
    w.Inset:SetPoint("TOPLEFT", 4, -60)
    w.Inset:SetPoint("BOTTOMRIGHT", -6, 26)
    local title = new("text", w, { size = 14, color = "gold", wrap = false, justifyH = "CENTER" })
    title:SetPoint("TOPLEFT", 40, -5)
    title:SetPoint("TOPRIGHT", -40, -5)
    w.SetTitle = function(_, t) title.text = t or "" end
  elseif template == "InsetFrameTemplate" then
    w.chrome = "inset"
  elseif template == "PanelTabButtonTemplate" then
    w.w, w.h = 100, 32
  elseif template == "LargeMoneyInputFrameTemplate" then
    -- the gold, silver and copper boxes (Blizzard_MoneyFrame's Shared/MoneyInputFrame.xml)
    local function box(coin, letters)
      local b = new("edit", w, { coin = coin, letters = letters, h = 33, numeric = true })
      b.SetAmount = function(self, n) self.text = tostring(n) end
      b.GetAmount = function(self) return tonumber(self.text) or 0 end
      b.Clear = function(self) self.text = "" end
      return b
    end
    w.CopperBox, w.SilverBox, w.GoldBox = box("copper", 2), box("silver", 2), box("gold", 7)
    w.CopperBox.w, w.SilverBox.w = 50, 50
    w.CopperBox:SetPoint("RIGHT")
    w.SilverBox:SetPoint("RIGHT", w.CopperBox, "LEFT", -6, 0)
    w.GoldBox:SetPoint("LEFT")
    w.GoldBox:SetPoint("RIGHT", w.SilverBox, "LEFT", -6, 0)
    local copper, silver, gold = w.CopperBox, w.SilverBox, w.GoldBox
    w.SetAmount = function(_, n)
      copper:SetAmount(n % 100)
      silver:SetAmount(math.floor((n % 10000) / 100))
      gold:SetAmount(math.floor(n / 10000))
    end
    w.GetAmount = function() return copper:GetAmount() + silver:GetAmount() * 100 + gold:GetAmount() * 10000 end
    w.Clear = function() copper:Clear() silver:Clear() gold:Clear() end
  end
  if kind == "check" then w.w, w.h = 22, 22 end
  if kind == "close" then w.w, w.h = 26, 26 end
  if name then env[name] = w end
  return w
end
env.UISpecialFrames = {}
env.ButtonFrameTemplate_HidePortrait = function() end
env.PanelTemplates_SetNumTabs = function() end
env.PanelTemplates_TabResize = function(tab, pad)
  local plainText = tab.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local width = 0
  for ch in plainText:gmatch("[%z\1-\127\194-\244][\128-\191]*") do width = width + (#ch > 1 and 12 or 6.7) end
  tab.w = math.max(64, width + 30 + (pad or 0))
end
env.PanelTemplates_SetTab = function(owner, id)
  for _, child in ipairs(owner.children) do
    if child.kind == "tab" then child.locked = child.wid == id end
  end
end
env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
env.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
env.SlashCmdList = {}
-- the game's own button texts, in the client's language
if ({ zhCN = true, zhTW = true })[os.getenv("FOS_LOCALE") or "zhCN"] then
  env.OKAY, env.CANCEL = "确定", "取消"
else
  env.OKAY, env.CANCEL = "Okay", "Cancel"
end
env.strtrim = function(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
env.time = function(t) if t then return os.time(t) end return NOW + math.floor(clock) end
env.date = function(fmt, t) return os.date(fmt, t or env.time()) end
env.GetTime = function() return 5000 + clock end
env.GetBuildInfo = function() return "1.60.1", "71346", "Dec 9 2026", 16001 end
env.WOW_PROJECT_ID, env.WOW_PROJECT_CAMELOT = 99, 99
env.UnitName = function() return fixture.me:match("^(%S+) (%S+)$") end
local tocVersion = "?"
do
  local toc = io.open("ForeverOrderSystem/ForeverOrderSystem.toc")
  if toc then
    tocVersion = toc:read("*a"):match("## Version:%s*([^\r\n]+)") or "?"
    toc:close()
  end
end
env.C_AddOns = { GetAddOnMetadata = function() return tocVersion end }
env.Enum = { GameRule = { HardcoreRuleset = 1, PvPRuleset = 2, RPRuleset = 3 } }
env.C_GameRules = { IsGameRuleActive = function(rule) return rule == 3 end }
env.C_Timer = {
  After = function(s, fn) timers[#timers + 1] = { at = clock + s, fn = fn } end,
  NewTicker = function() return { Cancel = function() end } end,
}
env.GetLocale = function() return os.getenv("FOS_LOCALE") or "zhCN" end
env.C_Spell = { GetSpellName = function(id) return fixture.spells[id] end }
env.C_Item = { GetItemNameByID = function(id) return fixture.items[id] end }
env.C_ChatInfo = {
  RegisterAddonMessagePrefix = function() return true end,
  SendAddonMessage = function() return 0 end,
}
env.C_PartyInfo = { InviteUnit = function() end }
env.ChatFrame_AddMessageEventFilter = function() end
env.ChatFrame_SendTell = function() end
env.hooksecurefunc = function() end
env.IsInGuild = function() return true end
env.GetNumGuildMembers = function() return #fixture.guild end
env.GetGuildRosterInfo = function(i)
  local m = fixture.guild[i]
  return m[1], nil, nil, nil, nil, nil, nil, nil, m[2]
end
env.C_TradeSkillUI = {
  GetRecipeSchematic = function(id)
    local mats = fixture.mats[id]
    if not mats then return { reagentSlotSchematics = {} } end
    local slots = {}
    for i, m in ipairs(mats) do slots[i] = { reagents = { { itemID = m[1] } }, quantityRequired = m[2] } end
    return { recipeID = id, reagentSlotSchematics = slots }
  end,
}
env.ForeverOrderSystemDB = fixture.db(NOW)

-- FOS_SCREEN=professions shows a stand-in for the game's profession window instead of the
-- addon's own, with a recipe selected, for the panel beside it
local PROFESSIONS = os.getenv("FOS_SCREEN") == "professions"
env.EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }
if PROFESSIONS then
  local pf = env.CreateFrame("Frame", "ProfessionsFrame", nil, "ButtonFrameTemplate")
  pf:SetSize(673, 520)
  pf:SetPoint("TOPLEFT", 40, -120)
  local caption = pf:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  caption:SetPoint("TOPLEFT", 16, -34)
  caption:SetText(fixture.professionCaption)
  pf.CraftingPage = env.CreateFrame("Frame", nil, pf)
  pf.CraftingPage.SchematicForm = { currentRecipeInfo = { recipeID = fixture.professionRecipe } }
end

local ns = {}
for _, file in ipairs(FILES) do
  local chunk = assert(loadfile("ForeverOrderSystem/" .. file .. ".lua"))
  setfenv(chunk, env)
  chunk("ForeverOrderSystem", ns)
end

local function settle()
  for _ = 1, 200 do
    -- timers due at the same moment run in the order they were set, as in the game
    table.sort(timers, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.seq < b.seq end)
    local t = table.remove(timers, 1)
    if not t then return end
    clock = math.max(clock, t.at)
    t.fn()
  end
end

fire("ADDON_LOADED", "ForeverOrderSystem")
fire("GUILD_ROSTER_UPDATE")
for _, peer in ipairs(fixture.online) do
  local c = ns.world().crafters[peer]
  local rev = ns.world().reviews[peer]
  fire("CHAT_MSG_ADDON", ns.PREFIX, "h;" .. (c and c.hash or "0") .. ";" .. (rev and rev.hash or "0") .. ";0", "WHISPER", peer)
end
settle()
if not PROFESSIONS then env.SlashCmdList.FOREVERORDERSYSTEM("") end
settle()

-- Replay -----------------------------------------------------------------------------

local byId = {}
for _, w in ipairs(widgets) do byId[w.id] = w end

local actionsFile = arg[1]
if actionsFile and actionsFile ~= "-" then
  local fh = io.open(actionsFile)
  if fh then
    for line in fh:lines() do
      local kind, id, rest = line:match("^(%a+) (%d+) ?(.*)$")
      for _, w in ipairs(widgets) do byId[w.id] = w end
      local w = byId[tonumber(id or "")]
      if w and w:IsVisible() then
        if kind == "click" then
          w:Click()
        elseif kind == "text" then
          w.text = rest
          if w.scripts.OnTextChanged then w.scripts.OnTextChanged(w, true) end
        elseif kind == "enter" then
          if w.scripts.OnEnterPressed then w.scripts.OnEnterPressed(w) end
        elseif kind == "wheel" then
          if w.scripts.OnMouseWheel then w.scripts.OnMouseWheel(w, tonumber(rest) or 0) end
        end
        settle()
      end
    end
    fh:close()
  end
end

-- Layout -----------------------------------------------------------------------------

local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- FOS_TEXT_SCALE widens every text, to see what a larger game font would collide with
local TEXT_SCALE = tonumber(os.getenv("FOS_TEXT_SCALE") or "") or 1

local function textWidth(s, size)
  size = size * TEXT_SCALE
  local w = 0
  for ch in plain(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    w = w + (#ch > 1 and size or size * 0.56)
  end
  return w
end

local function lineCount(w, width)
  -- a FontString that may not wrap shows one line, cut with an ellipsis
  if w.wrap == false then return 1 end
  if not width then return select(2, w.text:gsub("\n", "")) + 1 end
  -- lines break between words, as the game breaks them; a Chinese character is a word
  local n = 0
  for line in (plain(w.text) .. "\n"):gmatch("(.-)\n") do
    local lines, used = 1, 0
    for word, space in line:gmatch("([^ ]*)( ?)") do
      for piece in word:gmatch("[\228-\233][\128-\191][\128-\191]+") do end
      local chunks = {}
      -- a run of Chinese breaks after any character; a Latin word only as a whole
      for chunk in word:gmatch("[\226-\239][\128-\191][\128-\191]") do chunks[#chunks + 1] = chunk end
      if #chunks == 0 or word:find("[%w]") then chunks = { word } end
      for _, chunk in ipairs(chunks) do
        local cw = textWidth(chunk, w.size)
        if used > 0 and used + cw > width + 1 then
          lines, used = lines + 1, 0
        end
        used = used + cw
      end
      if space ~= "" then used = used + textWidth(" ", w.size) end
    end
    n = n + lines
  end
  return n
end

local rects = {}
local EDGE = {
  TOPLEFT = { "l", "t" }, TOP = { "cx", "t" }, TOPRIGHT = { "r", "t" },
  LEFT = { "l", "cy" }, CENTER = { "cx", "cy" }, RIGHT = { "r", "cy" },
  BOTTOMLEFT = { "l", "b" }, BOTTOM = { "cx", "b" }, BOTTOMRIGHT = { "r", "b" },
}

local function anchor(r, point)
  local e = EDGE[point]
  local x = e[1] == "l" and r.x or e[1] == "r" and r.x + r.w or r.x + r.w / 2
  local y = e[2] == "t" and r.y or e[2] == "b" and r.y + r.h or r.y + r.h / 2
  return x, y
end

local rect
function rect(w)
  if rects[w] then return rects[w] end
  if w.root then
    rects[w] = { x = 0, y = 0, w = SCREEN_W, h = SCREEN_H }
    return rects[w]
  end
  rects[w] = { x = 0, y = 0, w = 0, h = 0 }   -- guards against anchor loops
  local h = {}
  for _, p in ipairs(w.points) do
    local rr = rect(p.rel or w.parent)
    local ax, ay = anchor(rr, p.relPoint)
    local e = EDGE[p.point]
    h[e[1]] = ax + p.x
    h[e[2]] = ay - p.y
  end
  local width = w.w
  if w.kind == "text" and not width and not (h.l and h.r) then width = textWidth(w.text, w.size) + 2 end
  width = width or 0
  local x
  if h.l and h.r then x, width = h.l, h.r - h.l
  elseif h.l then x = h.l
  elseif h.r then x = h.r - width
  elseif h.cx then x = h.cx - width / 2
  else x = rect(w.parent).x end
  local height = w.h
  local need = w.kind == "text" and lineCount(w, width) * (w.size + 3 + (w.spacing or 0)) or nil
  if w.kind == "text" and not height then height = need end
  height = height or 0
  local y
  if h.t and h.b then y, height = h.t, h.b - h.t
  elseif h.t then y = h.t
  elseif h.b then y = h.b - height
  elseif h.cy then y = h.cy - height / 2
  else y = rect(w.parent).y end
  rects[w] = { x = x, y = y, w = width, h = height, need = need }
  return rects[w]
end
_G.__rect = rect

-- Output -----------------------------------------------------------------------------

local function str(s)
  return '"' .. tostring(s):gsub('[%c"\\]', function(c)
    if c == "\n" then return "\\n" end
    if c == '"' or c == "\\" then return "\\" .. c end
    return string.format("\\u%04x", c:byte())
  end) .. '"'
end

local function num(n) return string.format("%.1f", n) end

local STRATA = { DIALOG = 3, HIGH = 2 }
local function strataOf(w)
  while w do
    if w.strata then return STRATA[w.strata] or 1 end
    w = w.parent
  end
  return 1
end

local items = {}
for _, w in ipairs(widgets) do
  if not w.root and w:IsVisible() and (w.kind ~= "texture" or w.color) then
    local r = rect(w)
    local parts = {
      '"id":' .. w.id, '"kind":' .. str(w.kind), '"x":' .. num(r.x), '"y":' .. num(r.y),
      '"w":' .. num(r.w), '"h":' .. num(r.h), '"z":' .. strataOf(w),
    }
    if w.text ~= "" then parts[#parts + 1] = '"text":' .. str(w.text) end
    if w.size then parts[#parts + 1] = '"size":' .. w.size end
    if w.color and type(w.color) == "string" then parts[#parts + 1] = '"color":' .. str(w.color) end
    if type(w.color) == "table" then parts[#parts + 1] = '"fill":[' .. table.concat(w.color, ",") .. "]" end
    if w.bg then parts[#parts + 1] = '"bg":[' .. table.concat(w.bg, ",") .. "]" end
    if w.chrome then parts[#parts + 1] = '"chrome":' .. str(w.chrome) end
    if w.coin then parts[#parts + 1] = '"coin":' .. str(w.coin) end
    if w.backdrop then parts[#parts + 1] = '"backdrop":true' end
    if w.checked then parts[#parts + 1] = '"checked":true' end
    if w.locked then parts[#parts + 1] = '"locked":true' end
    if w.justifyH then parts[#parts + 1] = '"justify":' .. str(w.justifyH) end
    if w.wrap == false then parts[#parts + 1] = '"nowrap":true' end
    if r.need and r.need > r.h + 2 and plain(w.text) ~= "" then parts[#parts + 1] = '"clipped":true' end
    local top = w
    while top.parent and not top.parent.root do top = top.parent end
    parts[#parts + 1] = '"top":' .. top.id
    if w.scripts.OnClick then parts[#parts + 1] = '"click":true' end
    if w.scripts.OnMouseWheel then parts[#parts + 1] = '"wheel":true' end
    items[#items + 1] = "{" .. table.concat(parts, ",") .. "}"
  end
end
io.write('{"w":' .. SCREEN_W .. ',"h":' .. SCREEN_H .. ',"items":[' .. table.concat(items, ",\n") .. "]}\n")
