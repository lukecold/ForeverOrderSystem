local _, ns = ...

-- Every exchange between two clients is an addon WHISPER: realms can refuse addon
-- messages on chat channels (C_ChatInfo.AreOutgoingAddonChatMessagesRestricted).
--
-- Messages, fields separated by ";":
--   H;<recipe hash>          hello          h;<recipe hash>   its answer
--   Q                        send me your recipe list
--   R;<seq>;<total>;<profession>=<rids>   recipe list, in chunks, one profession each
--   O;<order line>           an order (Codec)          K;<id>;<rev>   it arrived
--   M?;<rid>                 what does this recipe take?   M;<rid>;<id*n,...>
--   QC                       send me your recipe catalog   C;<profession>=<rid:category:position,...>
--                            and its categories, one each  CK;<category>;<order>;<name>
--   QL                       send me your listing
--   L;<seq>;<total>;h;<t>;<note>       our listing: its time and note
--   L;<seq>;<total>;i;<rid:own:full,...>   and its items
--   LF;<owner>;<t>;<note>;<rid:own:full,...>   someone else's listing, passed on (unverified)
--   QE                       send me your reviews
--   E;<seq>;<total>;r;<key>;<about>;<score>;<t>;<rid>;<result>;<text>   one review
--   E;<seq>;<total>;v;<+key@reviewer,...>                               votes on reviews
--   F;<order line>           someone else's public order, passed on (unverified)
--   V;<id>                   is this order yours?          X;<id>   no such order
-- The hello carries more hashes: of the sender's reviews and votes, its catalog, its listing.

local Comm = {}
ns.Comm = Comm

local MAX = 250
Comm.MAX_ORDER = MAX - 2   -- an order line travels behind "O;"
local BURST, PER_SEC = 8, 1
local ACK_WAIT = 6
local HELLO_LIMIT = 40
local PEER_FRESH = 660
-- limits on what one player can make us store or send
local IN_BURST, IN_PER_SEC = 30, 2
local RECIPE_CHUNKS = 60
local OPEN_PER_CUSTOMER, BOOK_LIMIT = 8, 400
local LIST_EVERY = 60
local RELAY_PER_PEER, UNVERIFIED_LIMIT, UNVERIFIED_PER_RELAY = 20, 100, 30
local MAX_LIFETIME = 80 * 3600

local queue, slow = {}, {}
local tokens, stamp, ticker = BURST, nil, nil
local whispered = {}   -- [name] = GetTime() of our last whisper
local online = {}      -- [name] = GetTime() of the last message from them
local waiting = {}     -- [order id] = GetTime() until which an ack may still come
local incoming = {}    -- [name] = recipe chunks being received
local budget = {}      -- [name] = { tokens, stamp } for messages from them
local listSent = {}    -- [name] = { hash, at } of the recipe list we last sent them
local catalogSent = {} -- [name] = { hash, at } of the catalog we last sent them
local catalogAsked = {} -- [name] = the catalog hash we last asked them for
local listingSent = {} -- [name] = { hash, at } of the listing we last sent them
local listingAsked = {} -- [name] = the listing hash we last asked them for
local listingBuf = {}  -- [name] = listing messages being received
local LISTINGS_PER_PEER = 15
local reviewsSent = {} -- [name] = { hash, at } of the reviews we last sent them
local reviewBuf = {}   -- [name] = review messages being received
local asked = {}       -- [name] = { [rid] = true } reagent questions we are waiting on

Comm.online = online

-- The send queue, its throttle handling and the not-found filter below are adapted from
-- ForeverCraftOrder by xpdemon (MIT; see LICENSE-ForeverCraftOrder).
local function sendResult(res)
  if res == nil or res == true or res == 0 then return "ok" end
  local E = Enum and Enum.SendAddonMessageResult
  if res == false or res == 3 or res == 8
    or (E and (res == E.AddonMessageThrottle or res == E.ChannelThrottle)) then
    return "throttle"
  end
  return "error " .. tostring(res)
end

local function pump()
  local now = GetTime()
  tokens = math.min(BURST, tokens + (now - (stamp or now)) * PER_SEC)
  stamp = now
  while (queue[1] or slow[1]) and tokens >= 1 do
    local q = queue[1] and queue or slow
    local p = q[1]
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, ns.PREFIX, p.msg, "WHISPER", p.target)
    local kind = ok and sendResult(res) or ("error " .. tostring(res))
    if kind == "throttle" then
      tokens = 0
      break
    end
    table.remove(q, 1)
    tokens = tokens - 1
    if kind == "ok" then
      whispered[p.target] = GetTime()
    elseif ns.db.debug then
      ns.print("send failed", p.target, kind)
    end
  end
  if queue[1] or slow[1] then
    ticker = ticker or C_Timer.NewTicker(0.5, pump)
  elseif ticker then
    ticker:Cancel()
    ticker = nil
  end
end

function Comm.send(target, msg, low)
  if type(target) ~= "string" or target == "" or target == ns.me() then return end
  if #msg > MAX then
    ns.print(string.format(ns.L["消息过长，没有发给 %s。"], target))
    return
  end
  local q = low and slow or queue
  q[#q + 1] = { target = target, msg = msg }
  pump()
end

-- The guild roster: [name] = online or not. Also who a guild-only order may reach.
local guild = {}

local function readGuild()
  if not (GetNumGuildMembers and GetGuildRosterInfo) then return end
  local ok, total = pcall(GetNumGuildMembers)
  total = ok and tonumber(total) or 0
  if total == 0 and next(guild) and IsInGuild and IsInGuild() then return end   -- roster not loaded yet
  for name in pairs(guild) do guild[name] = nil end
  local me = ns.me()
  for i = 1, total do
    local okInfo, name, _, _, _, _, _, _, _, isOnline = pcall(GetGuildRosterInfo, i)
    name = okInfo and ns.normName(name)
    if name and name ~= me then guild[name] = isOnline and true or false end
  end
end

ns.on("GUILD_ROSTER_UPDATE", function()
  readGuild()
  ns.refresh()
end)

function Comm.inGuild(name) return guild[name] ~= nil end
function Comm.hasGuild() return next(guild) ~= nil end

-- Guild members: what the roster says. Others: heard from in the last PEER_FRESH seconds
-- (helloAll, run every few minutes, keeps asking).
function Comm.isOnline(name)
  if guild[name] ~= nil then return guild[name] end
  return online[name] ~= nil and GetTime() - online[name] < PEER_FRESH
end

-- Orders

-- True while an order we just whispered may still be acknowledged.
function Comm.awaiting(o) return (waiting[o.id] or 0) > GetTime() end

function Comm.sendOrder(o, target)
  Comm.send(target, "O;" .. ns.Codec.encode(o))
  if target == ns.Orders.counterpart(o, ns.me()) then
    waiting[o.id] = GetTime() + ACK_WAIT
    ns.after(ACK_WAIT + 0.2, ns.refresh)
  end
end

-- Sends an order we changed to everyone who holds a copy.
function Comm.push(o)
  local me = ns.me()
  local targets = {}
  if o.cust == me then
    if o.crafter ~= "" then targets[o.crafter] = true end
    for name in pairs(online) do
      if o.pub == 1 or (o.pub == 2 and guild[name] ~= nil) then targets[name] = true end
    end
  else
    targets[o.cust] = true
  end
  for name in pairs(targets) do Comm.sendOrder(o, name) end
  ns.refresh()
end

local STATE_NEWS = {
  A = "%s 接了你的订单：%s",
  R = "%s 拒绝了你的订单：%s",
  S = "%s 已寄出：%s",
  D = "订单已完成：%s（%s）",
  C = "%s 取消了订单：%s",
  O = "%s 放弃了订单，已重新开放：%s",
}

local function news(o, sender, result, before)
  local me = ns.me()
  local what = ns.qty(ns.Recipes.name(o.rid), o.qty)
  if result == "new" then
    if o.crafter == me then
      ns.notify(string.format(ns.L["%s 向你下单：%s"], o.cust, what))
    elseif o.pub ~= 0 and o.state == "O" and ns.Recipes.known(o.rid) then
      ns.notify(string.format(o.pub == 2 and ns.L["新的公会订单（你会做）：%s，来自 %s"]
        or ns.L["新的公开订单（你会做）：%s，来自 %s"], what, o.cust))
    end
  elseif result == "updated" and before ~= o.state and (o.cust == me or o.crafter == me or sender == o.cust) then
    local fmt = STATE_NEWS[o.state]
    if fmt and (o.cust == me or o.crafter == me) then
      if o.state == "D" then
        ns.notify(string.format(ns.L[fmt], what, sender))
      else
        ns.notify(string.format(ns.L[fmt], sender, what))
      end
    end
  end
end

-- An order that reached us, by whisper or by mail. Returns what Orders.receive said.
function Comm.accept(sender, incomingOrder, byMail)
  local me = ns.me()
  local known = ns.Orders.get(incomingOrder.id)
  if not known then
    -- a guild order is for the customer's guild only
    if incomingOrder.pub == 2 and incomingOrder.cust ~= me and guild[incomingOrder.cust] == nil then return "rejected" end
    local total, theirs = 0, 0
    for _, o in pairs(ns.Orders.all()) do
      total = total + 1
      if o.cust == sender and o.state == "O" then theirs = theirs + 1 end
    end
    if total >= BOOK_LIMIT or theirs >= OPEN_PER_CUSTOMER then return "rejected" end
  end
  local before = known and known.state
  local o, result = ns.Orders.receive(sender, incomingOrder, me)
  if not o then return result end
  local theirRev = incomingOrder.rev
  if result == "conflict" or (result == "stale" and theirRev < o.rev) then
    -- they hold an older or losing copy: ours goes back, by mail if they are away
    local involved = ns.Orders.counterpart(o, me) == sender or o.cust == me
    if involved and not ns.Orders.acked(o, sender) and not Comm.awaiting(o) then Comm.sendOrder(o, sender) end
  else
    ns.Orders.setAck(o, sender, theirRev)
    if not byMail then Comm.send(sender, "K;" .. o.id .. ";" .. theirRev) end
    news(o, sender, result, before)
    -- the other holders of a public order learn from the customer who took it
    if result == "updated" and o.cust == me and o.pub ~= 0 then
      for name in pairs(online) do
        if name ~= sender and (o.pub == 1 or guild[name] ~= nil) then Comm.sendOrder(o, name) end
      end
    end
  end
  ns.refresh()
  return result
end

-- Orders `name` should have and has not acknowledged.
local function resend(name)
  local me = ns.me()
  for _, o in pairs(ns.Orders.all()) do
    local mine = o.cust == me and (o.pub == 1 or (o.pub == 2 and guild[name] ~= nil))
      and o.crafter == "" and o.state == "O" and not ns.Orders.expired(o)
    local theirs = ns.Orders.counterpart(o, me) == name
    if (mine or theirs) and not ns.Orders.acked(o, name) then Comm.sendOrder(o, name) end
  end
end

-- Hello and recipe lists

-- A profession as it travels: its key, and its name in our language after a "~".
local function profField(key)
  if not key:match("^s%d+$") then return (ns.Codec.esc(key):gsub("[=,~]", "")) end
  local name = ns.SHARES_NAMES and (ns.db.profNames[key] or ns.Recipes.profName(key)) or ""
  return (ns.Codec.esc(key .. "~" .. name):gsub("[=,]", ""))
end

-- The key of a profession that came in, noting its name when it is in our language.
local function readProfField(field)
  field = ns.Codec.unesc(field)
  local key, name = field:match("^(s%d+)~(.*)$")
  if not key then return ns.clip(field, 30) end
  if name ~= "" and not ns.db.profNames[key] and ns.ourLanguage(name) then ns.db.profNames[key] = ns.clip(name, 30) end
  return key
end

local function sendRecipes(target)
  local recipes = ns.char().recipes
  local profs = {}
  for prof in pairs(recipes) do profs[#profs + 1] = prof end
  table.sort(profs)
  local chunks = {}
  for _, prof in ipairs(profs) do
    local head, cur = profField(prof) .. "=", ""
    for _, rid in ipairs(recipes[prof]) do
      local piece = (cur == "" and "" or ",") .. rid
      if #head + #cur + #piece > 200 then
        chunks[#chunks + 1] = head .. cur
        cur = tostring(rid)
      else
        cur = cur .. piece
      end
    end
    if cur ~= "" then chunks[#chunks + 1] = head .. cur end
  end
  if #chunks == 0 then chunks[1] = "" end
  for i, chunk in ipairs(chunks) do
    Comm.send(target, "R;" .. i .. ";" .. #chunks .. ";" .. chunk, true)
  end
end

local function sendReviews(target)
  local list, votes = ns.Reviews.outgoing()
  local msgs = {}
  for _, e in ipairs(list) do
    local r = e.r
    local head = table.concat({ "r", e.key, ns.Codec.esc(r.about), r.score, r.t, r.rid or 0, r.result or "D" }, ";")
    msgs[#msgs + 1] = head .. ";" .. ns.Codec.esc(ns.clip(r.text or "", MAX - 20 - #head))
  end
  local cur = ""
  for _, vote in ipairs(votes) do
    if cur ~= "" and #cur + #vote + 1 > 190 then
      msgs[#msgs + 1] = "v;" .. cur
      cur = ""
    end
    cur = cur .. (cur == "" and "" or ",") .. vote
  end
  if cur ~= "" then msgs[#msgs + 1] = "v;" .. cur end
  if #msgs == 0 then msgs[1] = "v;" end
  for i, msg in ipairs(msgs) do
    Comm.send(target, "E;" .. i .. ";" .. #msgs .. ";" .. msg, true)
  end
end

-- Public orders of other customers that `name` may not have heard of: passed on so they
-- outlive their customer's session. Only orders we got from the customer in person.
local function relay(name)
  local me, n = ns.me(), 0
  for _, o in pairs(ns.Orders.all()) do
    if n >= RELAY_PER_PEER then break end
    local reaches = o.pub == 1 or (o.pub == 2 and guild[name] ~= nil and guild[o.cust] ~= nil)
    if reaches and o.crafter == "" and o.state == "O" and not o._unverified
      and o.cust ~= me and o.cust ~= name and not ns.Orders.expired(o) then
      Comm.send(name, "F;" .. ns.Codec.encode(o), true)
      n = n + 1
    end
  end
end

-- Listings we have from their crafters in person, passed on to `name`.
local function relayListings(name)
  local n = 0
  for owner, l in pairs(ns.world().listings) do
    if n >= LISTINGS_PER_PEER then break end
    if not l.unverified and owner ~= name then
      local head = "LF;" .. ns.Codec.esc(owner) .. ";" .. (l.t or 0) .. ";" .. ns.Codec.esc(ns.clip(l.note or "", 30)) .. ";"
      local body = ""
      for _, entry in ipairs(ns.Listings.entries(ns.Listings.offers(owner))) do
        if #head + #body + #entry + 1 > MAX - 4 then break end
        body = body .. (body == "" and "" or ",") .. entry
      end
      Comm.send(name, head .. body, true)
      n = n + 1
    end
  end
end

local function verifyWith(name)
  for id, o in pairs(ns.Orders.all()) do
    if o._unverified and o.cust == name then Comm.send(name, "V;" .. id) end
  end
end

local function seen(name, hashes)
  local hash, reviewHash, catHash, listHash = (hashes or ""):match("^([^;]*);?([^;]*);?([^;]*);?(.*)$")
  local listing = ns.world().listings[name]
  if listHash == "0" then
    if listing then ns.Listings.remove(name) end
  elseif listHash ~= "" then
    if listing and not listing.unverified and listing.hash == listHash then
      listing.got = ns.now()
    elseif listingAsked[name] ~= listHash then
      listingAsked[name] = listHash
      Comm.send(name, "QL")
    end
  end
  if catHash ~= "" and catHash ~= "0" and catHash ~= ns.Recipes.catalogHash() and catalogAsked[name] ~= catHash then
    catalogAsked[name] = catHash
    Comm.send(name, "QC")
  end
  if reviewHash ~= "" and reviewHash ~= ns.Reviews.reportHash(name) then
    if reviewHash == "0" then ns.Reviews.report(name, {}, {}) else Comm.send(name, "QE") end
  end
  online[name] = GetTime()
  local c = ns.world().crafters[name]
  if c then c.seen = ns.now() end
  if hash and hash ~= "0" and (not c or c.hash ~= hash) then Comm.send(name, "Q") end
  if hash == "0" and c then
    c.recipes, c.hash = {}, "0"
  end
  ns.refresh()
end

-- The first message of a session from `name`, whatever it is: they are reachable now.
local function firstContact(name)
  resend(name)
  verifyWith(name)
  relay(name)
  relayListings(name)
end

local function helloText(cmd)
  return cmd .. ";" .. ns.Recipes.hash() .. ";" .. ns.Reviews.hash() .. ";" .. ns.Recipes.catalogHash()
    .. ";" .. ns.Listings.hash()
end

function Comm.hello(name)
  Comm.send(name, helloText("H"))
end

-- Everyone worth a hello: people we have orders with, crafters we know, the guild.
function Comm.helloAll()
  local me = ns.me()
  local names, count = {}, 0
  local function add(name)
    name = ns.normName(name)
    if name and name ~= me and not names[name] and count < HELLO_LIMIT then
      names[name] = true
      count = count + 1
    end
  end
  for _, o in pairs(ns.Orders.all()) do
    if not ns.Orders.ended(o) then add(ns.Orders.counterpart(o, me)) end
    if o._unverified then add(o.cust) end
  end
  readGuild()
  for name, isOnline in pairs(guild) do
    if isOnline then add(name) end
  end
  for name in pairs(ns.world().crafters) do add(name) end
  -- a passed-on listing is checked with its crafter
  for name, l in pairs(ns.world().listings) do
    if l.unverified then add(name) end
  end
  for name in pairs(names) do Comm.hello(name) end
  return count
end

-- Tells the peers we are in touch with that our recipe list or our reviews changed.
function Comm.announce()
  for name in pairs(online) do Comm.hello(name) end
end

-- Receiving

local handlers = {}

handlers.H = function(sender, hash)
  Comm.send(sender, helloText("h"))
  seen(sender, hash)
end

handlers.h = function(sender, hash) seen(sender, hash) end

-- True when `sender` was sent this very list less than LIST_EVERY seconds ago.
local function sentRecently(log, sender, hash)
  local last = log[sender]
  if last and last.hash == hash and GetTime() - last.at < LIST_EVERY then return true end
  log[sender] = { hash = hash, at = GetTime() }
  return false
end

local function sendCatalog(target)
  local by = ns.Recipes.catalogByProf()
  local profs, used = {}, {}
  for prof in pairs(by) do profs[#profs + 1] = prof end
  table.sort(profs)
  for _, prof in ipairs(profs) do
    local head, cur = profField(prof) .. "=", ""
    for _, rid in ipairs(by[prof]) do
      local m = ns.Recipes.meta(rid, true)
      local entry = m and (rid .. ":" .. m.c .. ":" .. m.o) or tostring(rid)
      if m then used[m.c] = true end
      local piece = (cur == "" and "" or ",") .. entry
      if #head + #cur + #piece > 220 then
        Comm.send(target, "C;" .. head .. cur, true)
        cur = entry
      else
        cur = cur .. piece
      end
    end
    if cur ~= "" then Comm.send(target, "C;" .. head .. cur, true) end
  end
  local keys = {}
  for key in pairs(used) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local c = ns.Recipes.category(key)
    local name = ns.SHARES_NAMES and c and c.n or ""
    if c then Comm.send(target, "CK;" .. key .. ";" .. c.o .. ";" .. ns.Codec.esc(ns.clip(name, 40)), true) end
  end
end

local function sendListing(target)
  local l = ns.Listings.mine()
  local msgs = { "h;" .. (l.t or 0) .. ";" .. ns.Codec.esc(l.note or "") }
  local cur = ""
  for _, entry in ipairs(ns.Listings.entries(ns.Listings.myItems())) do
    if cur ~= "" and #cur + #entry + 1 > 200 then
      msgs[#msgs + 1] = "i;" .. cur
      cur = ""
    end
    cur = cur .. (cur == "" and "" or ",") .. entry
  end
  if cur ~= "" then msgs[#msgs + 1] = "i;" .. cur end
  for i, msg in ipairs(msgs) do
    Comm.send(target, "L;" .. i .. ";" .. #msgs .. ";" .. msg, true)
  end
end

handlers.QL = function(sender)
  local hash = ns.Listings.hash()
  if hash ~= "0" and not sentRecently(listingSent, sender, hash) then sendListing(sender) end
end

handlers.L = function(sender, rest)
  local seq, total, kind, body = rest:match("^(%d+);(%d+);([hi]);(.*)$")
  seq, total = tonumber(seq), tonumber(total)
  if not seq or total > 20 then return end
  local buf = listingBuf[sender]
  if seq == 1 or not buf then
    buf = { n = 0, items = {} }
    listingBuf[sender] = buf
  end
  if seq ~= buf.n + 1 then
    listingBuf[sender] = nil
    return
  end
  buf.n = seq
  if kind == "h" then
    local t, note = body:match("^(%d+);(.*)$")
    buf.t, buf.note = tonumber(t), ns.clip(ns.Codec.unesc(note or ""), ns.Listings.MAX_NOTE)
  else
    ns.Listings.parse(body, buf.items)
  end
  if seq < total then return end
  listingBuf[sender] = nil
  if not buf.t or not next(buf.items) then return end
  local rec = { t = buf.t, note = buf.note, items = buf.items }
  rec.hash = ns.Listings.hashOf(rec.note, rec.t, rec.items)
  ns.Listings.receive(sender, rec)
  ns.refresh()
end

handlers.LF = function(sender, rest)
  local owner, t, note, body = rest:match("^([^;]+);(%d+);([^;]*);(.*)$")
  if not owner then return end
  owner = ns.normName(ns.Codec.unesc(owner))
  t = tonumber(t)
  if not owner or owner == sender or t > ns.now() + 86400 then return end
  local items = ns.Listings.parse(body)
  if not next(items) then return end
  local rec = { t = t, note = ns.clip(ns.Codec.unesc(note), ns.Listings.MAX_NOTE), items = items }
  if ns.Listings.receive(owner, rec, sender) then
    if online[owner] then Comm.send(owner, "QL") else Comm.hello(owner) end
    ns.refresh()
  end
end

handlers.CK = function(sender, rest)
  local key, order, name = rest:match("^(%w+);(%d+);(.*)$")
  if not key or #key > 12 or ns.db.categories[key] then return end
  name = ns.clip(ns.Codec.unesc(name), 40)
  -- a name in another language, or none, stays out: the category is named from our client
  ns.db.categories[key] = { n = name ~= "" and ns.ourLanguage(name) and name or nil, o = math.min(tonumber(order), 100000) }
  ns.refresh()
end

handlers.QC = function(sender)
  if not sentRecently(catalogSent, sender, ns.Recipes.catalogHash()) then sendCatalog(sender) end
end

handlers.C = function(sender, rest)
  local prof, list = rest:match("^([^=]+)=(.*)$")
  if not prof then return end
  local ids, meta = {}, {}
  for entry in list:gmatch("[^,]+") do
    local rid, key, order = entry:match("^(%d+):(%w+):(%d+)$")
    rid = tonumber(rid or entry:match("^(%d+)$"))
    if rid and #ids < 60 then
      ids[#ids + 1] = rid
      if key and #key <= 12 then meta[rid] = { c = key, o = math.min(tonumber(order), 100000) } end
    end
  end
  ns.Recipes.catalogAdd(readProfField(prof), ids, sender, meta)
end

handlers.Q = function(sender)
  if not sentRecently(listSent, sender, ns.Recipes.hash()) then sendRecipes(sender) end
end

handlers.R = function(sender, rest)
  local seq, total, list = rest:match("^(%d+);(%d+);(.*)$")
  seq, total = tonumber(seq), tonumber(total)
  if not seq or total > RECIPE_CHUNKS then return end
  local buf = incoming[sender]
  if seq == 1 or not buf then
    buf = { n = 0, set = {} }
    incoming[sender] = buf
  end
  if seq ~= buf.n + 1 then
    incoming[sender] = nil
    return
  end
  buf.n = seq
  local prof, ids = list:match("^([^=]*)=(.*)$")
  prof = prof and prof ~= "" and readProfField(prof) or true
  for rid in (ids or list):gmatch("%d+") do buf.set[tonumber(rid)] = prof end
  if seq < total then return end
  incoming[sender] = nil
  local ids = {}
  for rid in pairs(buf.set) do ids[#ids + 1] = rid end
  table.sort(ids)
  local h = 7
  for _, rid in ipairs(ids) do h = (h * 31 + rid) % 2147483647 end
  ns.world().crafters[sender] = {
    recipes = buf.set, seen = ns.now(),
    hash = #ids == 0 and "0" or (tostring(h) .. "." .. #ids),
  }
  ns.refresh()
end

handlers.QE = function(sender)
  if not sentRecently(reviewsSent, sender, ns.Reviews.hash()) then sendReviews(sender) end
end

handlers.E = function(sender, rest)
  local seq, total, kind, body = rest:match("^(%d+);(%d+);([rv]);(.*)$")
  seq, total = tonumber(seq), tonumber(total)
  if not seq or total > 100 then return end
  local buf = reviewBuf[sender]
  if seq == 1 or not buf then
    buf = { n = 0, reviews = {}, votes = {}, parts = {} }
    reviewBuf[sender] = buf
  end
  if seq ~= buf.n + 1 then
    reviewBuf[sender] = nil
    return
  end
  buf.n = seq
  if kind == "r" then
    local key, about, score, t, rid, result, text = body:match("^(%x+[CU]);([^;]*);(%d);(%d+);(%d+);([DF]);(.*)$")
    if key then
      buf.reviews[key] = {
        about = ns.Codec.unesc(about), role = key:sub(-1), score = tonumber(score), t = tonumber(t),
        rid = tonumber(rid), result = result, text = ns.clip(ns.Codec.unesc(text), ns.Reviews.MAX_TEXT),
      }
      buf.parts[#buf.parts + 1] = key .. score .. t
    end
  else
    for vote in body:gmatch("[^,]+") do
      if #buf.votes < 200 then buf.votes[#buf.votes + 1] = vote end
    end
  end
  if seq < total then return end
  reviewBuf[sender] = nil
  -- the same hash the sender computes, so an unchanged list is not asked for again
  local s, h = table.concat(buf.parts, ",") .. "/" .. table.concat(buf.votes, ","), 7
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
  ns.Reviews.report(sender, buf.reviews, buf.votes, h .. "." .. (#buf.parts + #buf.votes))
  ns.refresh()
end

handlers.F = function(sender, rest)
  local o = ns.Codec.decode(rest)
  local me, now = ns.me(), ns.now()
  if not o or ns.Orders.get(o.id) then return end
  if o.pub == 0 or o.crafter ~= "" or o.state ~= "O" or o.cust == sender or o.cust == me then return end
  if o.pub == 2 and guild[o.cust] == nil then return end
  if o.expires <= now or o.expires > now + MAX_LIFETIME then return end
  local total, fromRelay, fromCust = 0, 0, 0
  for _, k in pairs(ns.Orders.all()) do
    if k._unverified then
      total = total + 1
      if k._via == sender then fromRelay = fromRelay + 1 end
    end
    if k.cust == o.cust and k.state == "O" then fromCust = fromCust + 1 end
  end
  if total >= UNVERIFIED_LIMIT or fromRelay >= UNVERIFIED_PER_RELAY or fromCust >= OPEN_PER_CUSTOMER then return end
  ns.Orders.adopt(o, sender)
  if ns.Recipes.known(o.rid) then
    ns.notify(string.format(ns.L["公开订单（未核实，经 %s 转发）：%s×%d，顾客 %s 上线后才能接"],
      sender, ns.Recipes.name(o.rid), o.qty, o.cust))
  end
  if online[o.cust] then Comm.send(o.cust, "V;" .. o.id) else Comm.hello(o.cust) end
  ns.refresh()
end

handlers.V = function(sender, id)
  local o = ns.Orders.get(id)
  if o and o.cust == ns.me() then
    Comm.sendOrder(o, sender)
  else
    Comm.send(sender, "X;" .. id)
  end
end

handlers.X = function(sender, id)
  local o = ns.Orders.get(id)
  if o and o._unverified and o.cust == sender then
    ns.Orders.remove(id)
    ns.refresh()
  end
end

handlers.O = function(sender, rest)
  local order = ns.Codec.decode(rest)
  if order then Comm.accept(sender, order, false) end
end

handlers.K = function(sender, rest)
  local id, rev = rest:match("^(%x+);(%d+)$")
  local o = id and ns.Orders.get(id)
  if o then
    ns.Orders.setAck(o, sender, tonumber(rev))
    ns.refresh()
  end
end

handlers["M?"] = function(sender, rest)
  local rid = tonumber(rest)
  local mats = rid and ns.Recipes.mats(rid)
  if not mats then return end
  local parts = {}
  for i, m in ipairs(mats) do parts[i] = m.id .. "*" .. m.n end
  Comm.send(sender, "M;" .. rid .. ";" .. table.concat(parts, ","))
end

function Comm.askMats(name, rid)
  asked[name] = asked[name] or {}
  asked[name][rid] = true
  Comm.send(name, "M?;" .. rid)
end

handlers.M = function(sender, rest)
  local rid, list = rest:match("^(%d+);(.*)$")
  rid = tonumber(rid)
  if not rid or not (asked[sender] and asked[sender][rid]) then return end
  asked[sender][rid] = nil
  local mats = {}
  for id, n in list:gmatch("(%d+)%*(%d+)") do mats[#mats + 1] = { id = tonumber(id), n = tonumber(n) } end
  ns.Recipes.remember(rid, mats, sender)
  ns.refresh()
end

ns.on("CHAT_MSG_ADDON", function(prefix, text, chatType, sender)
  if ns.str(prefix) ~= ns.PREFIX or ns.str(chatType) ~= "WHISPER" then return end
  text, sender = ns.str(text), ns.normName(sender)
  if not text or not sender or sender == ns.me() then return end
  local cmd, rest = text:match("^([^;]*);?(.*)$")
  local handler = handlers[cmd]
  if not handler then return end
  local now = GetTime()
  local b = budget[sender]
  if not b then
    b = { tokens = IN_BURST, stamp = now }
    budget[sender] = b
  end
  b.tokens = math.min(IN_BURST, b.tokens + (now - b.stamp) * IN_PER_SEC)
  b.stamp = now
  if b.tokens < 1 then return end
  b.tokens = b.tokens - 1
  local first = not online[sender]
  online[sender] = GetTime()
  if first then firstContact(sender) end
  local ok, err = pcall(handler, sender, rest)
  if not ok and ns.db.debug then ns.print("handler error", cmd, err) end
end)

-- A whisper to someone offline is answered by a system line, not by an error: keep that
-- line out of the chat for the names we whispered, and note that they are away.

local notFound
local function offlineName(msg)
  if notFound == nil then
    local fmt = ns.str(ERR_CHAT_PLAYER_NOT_FOUND_S)
    notFound = fmt and ("^" .. fmt:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%%s", "(.+)") .. "$") or false
  end
  return notFound and msg:match(notFound)
end

local function systemFilter(_, _, msg)
  msg = ns.str(msg)
  local name = msg and offlineName(msg)
  if not name or not whispered[name] or GetTime() - whispered[name] > 10 then return false end
  online[name] = nil
  if guild[name] then guild[name] = false end
  local me = ns.me()
  for _, o in pairs(ns.Orders.all()) do
    if ns.Orders.counterpart(o, me) == name then waiting[o.id] = nil end
  end
  ns.refresh()
  return true
end

local filtering
function Comm.init()
  pcall(C_ChatInfo.RegisterAddonMessagePrefix, ns.PREFIX)
  if filtering then return end
  filtering = true
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if add then pcall(add, "CHAT_MSG_SYSTEM", systemFilter) end
end
