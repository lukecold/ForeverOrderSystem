local _, ns = ...

-- Recipes are identified by their spell ID. This character's recipes are read whenever a
-- profession window opens, through whichever API this client answers with: the modern
-- C_TradeSkillUI, the classic trade skill globals, or the classic craft globals
-- (Enchanting). Reagents always come from the client, never from a bundled table.

local Recipes = {}
ns.Recipes = Recipes

local function call(fn, ...)
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end

function Recipes.name(rid)
  local name
  if C_Spell and C_Spell.GetSpellName then name = ns.str(C_Spell.GetSpellName(rid)) end
  if not name and GetSpellInfo then name = ns.str((GetSpellInfo(rid))) end
  return name or ("#" .. rid)
end

-- Professions are kept by key: "s" .. skill line ID where the client gives one, so that
-- clients in different languages agree on them, else the profession's name (the classic
-- window gives no ID). Recipes.profName turns a key into a name in this client's language.
function Recipes.profKey(skillLine, name)
  if type(skillLine) == "number" and skillLine > 0 then return "s" .. skillLine end
  return name
end

-- A name another player passed on, kept only in this client's language: Chinese on a Chinese
-- client, else English. Latin letters and punctuation stand for English: a client in another
-- language passes on no names, but older versions did. Refused by their UTF-8 lead byte:
-- Greek to Arabic (CE-DF), Indic to Georgian (E0-E1), kana, CJK and Hangul (E3-ED), and the
-- rest (EE-F4); E2, punctuation such as "–" and "’", stays.
function ns.ourLanguage(name)
  local chinese = name:find("[\228-\233][\128-\191][\128-\191]") ~= nil
  if ns.CHINESE then return chinese end
  return not name:find("[\206-\225\227-\244]")
end

local profNames = {}
function Recipes.profName(key)
  if type(key) ~= "string" then return ns.L["其他"] end
  local id = tonumber(key:match("^s(%d+)$"))
  if not id then return key end
  if profNames[key] then return profNames[key] end
  local name
  local okSkill, skill = call(C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID, id)
  if okSkill and type(skill) == "table" then name = ns.str(skill.name) end
  if not name or name == "" then
    local okName, n = call(C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName, id)
    name = okName and ns.str(n) or nil
  end
  if not name or name == "" then
    local okInfo, info = call(C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID, id)
    name = okInfo and type(info) == "table" and ns.str(info.professionName) or nil
  end
  if not name or name == "" then name = ns.db.profNames[key] end
  if not name or name == "" then return string.format(ns.L["专业 %d"], id) end
  profNames[key] = name
  return name
end

-- Reagents read from the client right now, for any recipe; nil when it has no answer.
function Recipes.liveMats(rid)
  local T = C_TradeSkillUI
  local ok, schematic = call(T and T.GetRecipeSchematic, rid, false)
  if not ok or type(schematic) ~= "table" or type(schematic.reagentSlotSchematics) ~= "table" then return nil end
  local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
  local mats = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics) do
    local required = slot.required ~= false and (basic == nil or slot.reagentType == nil or slot.reagentType == basic)
    local first = type(slot.reagents) == "table" and slot.reagents[1]
    if required and first and type(first.itemID) == "number" and type(slot.quantityRequired) == "number" then
      mats[#mats + 1] = { id = first.itemID, n = slot.quantityRequired }
    end
  end
  if #mats == 0 then return nil end
  return mats
end

-- The item a recipe makes, when it makes one (an enchant makes none).
function Recipes.output(rid)
  local T = C_TradeSkillUI
  local ok, schematic = call(T and T.GetRecipeSchematic, rid, false)
  local id = ok and type(schematic) == "table" and schematic.outputItemID
  return type(id) == "number" and id > 0 and id or nil
end

-- Reagents of a recipe and where they came from: "live" (the client, now) or "cache"
-- (read earlier from a profession window, ours or a crafter's).
function Recipes.mats(rid)
  local live = Recipes.liveMats(rid)
  if live then return live, "live" end
  local cached = ns.db.mats[rid]
  if cached then return cached.list, "cache" end
  return nil
end

-- `from` names the player who told us; what our own profession window showed is never
-- replaced by what someone else says.
function Recipes.remember(rid, mats, from)
  if not mats or #mats == 0 then return end
  local had = ns.db.mats[rid]
  if from and had and not had.from then return end
  ns.db.mats[rid] = { list = mats, t = ns.now(), from = from }
end

local function linkId(link, ...)
  link = ns.str(link)
  if not link then return nil end
  for i = 1, select("#", ...) do
    local id = link:match("|H" .. select(i, ...) .. ":(%d+)")
    if id then return tonumber(id) end
  end
  return nil
end

local function modernScan()
  local T = C_TradeSkillUI
  if not T or not T.GetAllRecipeIDs or not T.GetRecipeInfo then return nil end
  for _, check in ipairs({ T.IsTradeSkillLinked, T.IsTradeSkillGuild, T.IsNPCCrafting }) do
    local ok, other = call(check)
    if ok and other then return nil end
  end
  -- while the window loads it can answer with another profession's list, or no name
  local okChanging, changing = call(T.IsDataSourceChanging)
  if okChanging and changing then return nil end
  local okReady, ready = call(T.IsTradeSkillReady)
  if okReady and ready == false then return nil end
  local ok, ids = call(T.GetAllRecipeIDs)
  if not ok or type(ids) ~= "table" or #ids == 0 then return nil end
  local okBase, base = call(T.GetBaseProfessionInfo)
  local name = okBase and type(base) == "table" and ns.str(base.professionName)
  if not name or name == "" then return nil end
  local prof = Recipes.profKey(base.professionID, name)
  ns.db.profNames[prof] = name
  local list = {}
  local all, meta, cats = {}, {}, {}
  for i, rid in ipairs(ids) do
    local okInfo, info = call(T.GetRecipeInfo, rid)
    if okInfo and type(info) == "table" then
      all[#all + 1] = rid
      -- the window's own grouping: the recipe's category, and its place in the list
      local catID = type(info.categoryID) == "number" and info.categoryID or nil
      if catID then
        local key = tostring(catID)
        if not cats[key] then
          local okCat, c = call(T.GetCategoryInfo, catID)
          local name = okCat and type(c) == "table" and ns.str(c.name)
          if name and name ~= "" then
            cats[key] = { n = name, o = type(c.uiOrder) == "number" and c.uiOrder or i }
          end
        end
        if cats[key] then meta[rid] = { c = key, o = i } end
      end
      if info.learned == true then
        list[#list + 1] = rid
        Recipes.remember(rid, Recipes.liveMats(rid))
      end
    end
  end
  -- the window lists the recipes not learned yet too: all of them go into the catalog
  Recipes.catalogAdd(prof, all, nil, meta, cats)
  return prof, list
end

local function classicScan()
  if not GetNumTradeSkills or not GetTradeSkillInfo or not GetTradeSkillRecipeLink then return nil end
  if IsTradeSkillLinked and IsTradeSkillLinked() then return nil end
  local prof = GetTradeSkillLine and ns.str((GetTradeSkillLine()))
  if not prof or prof == "" or prof == "UNKNOWN" then return nil end
  local list, meta, cats, header = {}, {}, {}, nil
  for i = 1, GetNumTradeSkills() do
    local name, kind = GetTradeSkillInfo(i)
    if kind == "header" then header = Recipes.headerCategory(cats, ns.str(name), i) end
    local rid = kind ~= "header" and linkId(GetTradeSkillRecipeLink(i), "enchant", "spell")
    if rid then
      list[#list + 1] = rid
      if header then meta[rid] = { c = header, o = i } end
      local mats = {}
      for j = 1, (GetTradeSkillNumReagents and GetTradeSkillNumReagents(i)) or 0 do
        local _, _, count = GetTradeSkillReagentInfo(i, j)
        local item = linkId(GetTradeSkillReagentItemLink(i, j), "item")
        if item and type(count) == "number" then mats[#mats + 1] = { id = item, n = count } end
      end
      Recipes.remember(rid, mats)
    end
  end
  if #list == 0 then return nil end
  Recipes.catalogAdd(prof, list, nil, meta, cats)
  return prof, list
end

local function craftScan()
  if not GetNumCrafts or not GetCraftInfo or not GetCraftRecipeLink then return nil end
  local prof = GetCraftDisplaySkillLine and ns.str((GetCraftDisplaySkillLine()))
  if not prof or prof == "" then return nil end
  local list, meta, cats, header = {}, {}, {}, nil
  for i = 1, GetNumCrafts() do
    local name, _, kind = GetCraftInfo(i)
    if kind == "header" then header = Recipes.headerCategory(cats, ns.str(name), i) end
    local rid = kind ~= "header" and linkId(GetCraftRecipeLink(i), "enchant", "spell")
    if rid then
      list[#list + 1] = rid
      if header then meta[rid] = { c = header, o = i } end
      local mats = {}
      for j = 1, (GetCraftNumReagents and GetCraftNumReagents(i)) or 0 do
        local _, _, count = GetCraftReagentInfo(i, j)
        local item = linkId(GetCraftReagentItemLink(i, j), "item")
        if item and type(count) == "number" then mats[#mats + 1] = { id = item, n = count } end
      end
      Recipes.remember(rid, mats)
    end
  end
  if #list == 0 then return nil end
  Recipes.catalogAdd(prof, list, nil, meta, cats)
  return prof, list
end

-- The catalog: every recipe the game has, as rid -> profession name, whether anyone we
-- know can make it or not. It is filled from profession windows (ours, and other addon
-- users', who send theirs): the client lists a profession's unlearned recipes too.
local CATALOG_LIMIT = 8000
local catalogHash

local function validRid(rid)
  return type(rid) == "number" and rid > 0 and rid < 2147483647 and rid == math.floor(rid)
end

-- A header of a classic list as a category: a key made of letters and digits only (it
-- travels inside "rid:key:order" entries), the same on every client for the same name.
function Recipes.headerCategory(cats, name, order)
  if not name or name == "" then return nil end
  local h = 7
  for i = 1, #name do h = (h * 31 + name:byte(i)) % 2147483647 end
  local key = "h" .. h
  cats[key] = cats[key] or { n = name, o = order }
  return key
end

-- Where a recipe sits in its profession's window: { c = category key, o = position }.
-- `stored`: only what a profession window gave (ours, or a player's), the one we pass on.
-- Otherwise a recipe no window listed takes its category from the client, when the client
-- tells it, placed after those a window ordered.
local fromClient = {}
function Recipes.meta(rid, stored)
  local m = ns.db.recipeMeta[rid]
  if m or stored then return m end
  if fromClient[rid] == nil then
    fromClient[rid] = false
    local T = C_TradeSkillUI
    local ok, info = call(T and T.GetRecipeInfo, rid)
    local catID = ok and type(info) == "table" and type(info.categoryID) == "number" and info.categoryID
    if catID then
      local key = tostring(catID)
      if not ns.db.categories[key] then
        local okCat, c = call(T.GetCategoryInfo, catID)
        local name = okCat and type(c) == "table" and ns.str(c.name)
        if name and name ~= "" then
          ns.db.categories[key] = { n = name, o = type(c.uiOrder) == "number" and c.uiOrder or 100000 }
        end
      end
      if ns.db.categories[key] then fromClient[rid] = { c = key, o = 100000 } end
    end
  end
  return fromClient[rid] or nil
end

function Recipes.category(key) return key and ns.db.categories[key] end

-- A category's name in this client's language: as we read or were told it, else as the
-- client tells it now, else a numbered stand-in.
function Recipes.categoryName(key)
  local c = Recipes.category(key)
  if c and c.n then return c.n end
  local id = tonumber(key)
  if id then
    local ok, info = call(C_TradeSkillUI and C_TradeSkillUI.GetCategoryInfo, id)
    local name = ok and type(info) == "table" and ns.str(info.name)
    if name and name ~= "" then
      if c then c.n = name end
      return name
    end
    return string.format(ns.L["分类 %s"], key)
  end
  return ns.L["其他"]
end

-- A profession that came by name: its key, when we know a key by that name.
local function keyOf(prof)
  if prof:match("^s%d+$") then return prof end
  for key, name in pairs(ns.db.profNames) do
    if name == prof and key:match("^s%d+$") then return key end
  end
  return prof
end

-- Adds recipes to the catalog; `from` names the player who sent them (nil: our own
-- window). `meta` and `cats` give their categories: ours replace what we had, a
-- player's fill in only what we lack. A sent recipe is kept only if this client knows it as a recipe: once the
-- client has shown it can read the reagents of recipes, one it has none for is refused.
-- Returns how many were new.
function Recipes.catalogAdd(prof, ids, from, meta, cats)
  if type(prof) ~= "string" or prof == "" then return 0 end
  prof = keyOf(prof)
  local name = prof:match("^s%d+$") and ns.db.profNames[prof]
  if name and name ~= prof then
    -- recipes kept under this profession's name (from before professions had keys, or
    -- relayed so by an older client) go under its key, where its categories can reach them
    for rid, p in pairs(ns.db.catalog) do
      if p == name then ns.db.catalog[rid] = prof end
    end
  end
  local changedMeta = false
  for key, c in pairs(cats or {}) do
    if not from or not ns.db.categories[key] then
      ns.db.categories[key] = c
      changedMeta = true
    end
  end
  local cat = ns.db.catalog
  local size = 0
  for _ in pairs(cat) do size = size + 1 end
  local added = 0
  for _, rid in ipairs(ids) do
    if validRid(rid) and not cat[rid] and size < CATALOG_LIMIT then
      local ok = not from
      if from then
        local mats = Recipes.liveMats(rid)
        if mats then ns.db.schematicWorks = true end
        if mats or not ns.db.schematicWorks then
          ok = Recipes.name(rid):sub(1, 1) ~= "#"
        end
      end
      if ok then
        cat[rid] = prof
        size, added = size + 1, added + 1
      end
    elseif validRid(rid) and not from and cat[rid] ~= prof then
      cat[rid] = prof
    end
    local m = meta and meta[rid]
    if m and cat[rid] == prof and (not from or not ns.db.recipeMeta[rid]) then
      local had = ns.db.recipeMeta[rid]
      if not had or had.c ~= m.c or had.o ~= m.o then
        ns.db.recipeMeta[rid] = m
        changedMeta = true
      end
    end
  end
  if changedMeta and added == 0 then
    catalogHash = nil
    if ns.Comm and not from then ns.Comm.announce() end
    ns.refresh()
  end
  if added > 0 then
    catalogHash = nil
    if ns.Comm and not from then ns.Comm.announce() end
    ns.refresh()
  end
  return added
end

function Recipes.catalogHash()
  if catalogHash then return catalogHash end
  local n, h = 0, 0
  for rid in pairs(ns.db.catalog) do
    n = n + 1
    local m = ns.db.recipeMeta[rid]
    h = (h + rid * 2654435761 + (m and 7919 or 0)) % 2147483647
  end
  catalogHash = n == 0 and "0" or (h .. "." .. n)
  return catalogHash
end

-- The catalog by profession: prof -> sorted list of rids.
function Recipes.catalogByProf()
  local by = {}
  for rid, prof in pairs(ns.db.catalog) do
    by[prof] = by[prof] or {}
    table.insert(by[prof], rid)
  end
  for _, list in pairs(by) do table.sort(list) end
  return by
end

local function save(prof, list)
  if not prof then return end
  table.sort(list)
  local char = ns.char()
  local name = ns.db.profNames[prof]
  if name and name ~= prof then char.recipes[name] = nil end
  local before = char.recipes[prof]
  local changed = not before or #before ~= #list
  if not changed then
    for i = 1, #list do
      if before[i] ~= list[i] then changed = true break end
    end
  end
  if not changed then return end
  char.recipes[prof] = list
  if char.listing then
    for rid in pairs(char.listing.items) do
      if not Recipes.known(rid) then char.listing.items[rid] = nil end
    end
  end
  ns.print(string.format(ns.L["已记录 %s 的 %d 个配方"], Recipes.profName(prof), #list))
  if ns.Comm then ns.Comm.announce() end
  ns.refresh()
end

function Recipes.scan()
  local ok, prof, list = pcall(modernScan)
  if not ok or not prof then ok, prof, list = pcall(classicScan) end
  if ok and prof then save(prof, list) end
end

function Recipes.scanCraft()
  local ok, prof, list = pcall(craftScan)
  if ok and prof then save(prof, list) end
end

local queued = {}
local function schedule(which)
  if queued[which] then return end
  queued[which] = true
  ns.after(0.5, function()
    queued[which] = false
    Recipes[which]()
  end)
end

ns.on("TRADE_SKILL_SHOW", function() schedule("scan") end)
ns.on("TRADE_SKILL_UPDATE", function() schedule("scan") end)
ns.on("TRADE_SKILL_LIST_UPDATE", function() schedule("scan") end)
ns.on("TRADE_SKILL_DATA_SOURCE_CHANGED", function() schedule("scan") end)
ns.on("CRAFT_SHOW", function() schedule("scanCraft") end)
ns.on("CRAFT_UPDATE", function() schedule("scanCraft") end)

-- What `name`'s recipe list says about `rid`: true or false when we have the list (one
-- of our own characters, or a list the crafter sent), nil when we do not.
local function listSays(name, rid)
  local char = ns.db.chars[name]
  if char then
    if char.ruleset ~= ns.ruleset or not next(char.recipes or {}) then return nil end
    for _, list in pairs(char.recipes) do
      for _, id in ipairs(list) do
        if id == rid then return true end
      end
    end
    return false
  end
  local c = ns.world().crafters[name]
  if c and c.hash and c.hash ~= "" and c.hash ~= "0" and next(c.recipes or {}) then
    return c.recipes[rid] ~= nil
  end
  return nil
end

Recipes.listSays = listSays

-- Whether `name` can make `rid`: his recipe list decides when we have it; without it, a
-- listing he sent in person counts as knowing (he can list only what he knows). Nil when
-- we cannot tell.
function Recipes.crafterKnows(name, rid)
  local says = listSays(name, rid)
  if says ~= nil then return says end
  local listing = ns.Listings.of(name)
  if listing and not listing.unverified and listing.items[rid] then return true end
  return nil
end

-- Every recipe ID this character knows, sorted.
function Recipes.mine()
  local all = {}
  for _, list in pairs(ns.char().recipes) do
    for _, rid in ipairs(list) do all[#all + 1] = rid end
  end
  table.sort(all)
  return all
end

function Recipes.known(rid)
  for _, list in pairs(ns.char().recipes) do
    for _, id in ipairs(list) do
      if id == rid then return true end
    end
  end
  return false
end

-- What a peer compares to know whether its copy of our recipe list is current.
function Recipes.hash()
  local all = Recipes.mine()
  if #all == 0 then return "0" end
  local h = 7
  for _, rid in ipairs(all) do h = (h * 31 + rid) % 2147483647 end
  return tostring(h) .. "." .. #all
end

-- rid -> list of crafter names, from the crafters we have heard from; and rid -> the
-- name of its profession, as the crafter's client called it (nil when not told).
function Recipes.index()
  local index, profOf = {}, {}
  for name, c in pairs(ns.world().crafters) do
    for rid, prof in pairs(c.recipes or {}) do
      index[rid] = index[rid] or {}
      table.insert(index[rid], name)
      if type(prof) == "string" and not profOf[rid] then profOf[rid] = prof end
    end
  end
  for name, l in pairs(ns.world().listings) do
    if not ns.world().crafters[name] then
      for rid in pairs(ns.Listings.offers(name)) do
        index[rid] = index[rid] or {}
        table.insert(index[rid], name)
      end
    end
  end
  local me = ns.me()
  for name, char in pairs(ns.db.chars) do
    if name ~= me and char.ruleset == ns.ruleset and not ns.world().crafters[name] then
      for prof, list in pairs(char.recipes or {}) do
        for _, rid in ipairs(list) do
          index[rid] = index[rid] or {}
          table.insert(index[rid], name)
          profOf[rid] = profOf[rid] or prof
        end
      end
    end
  end
  for _, names in pairs(index) do table.sort(names) end
  return index, profOf
end
