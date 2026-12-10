local _, ns = ...

-- Ratings, 1 to 5. A rating belongs to one order that was completed or failed: its
-- customer rates the crafter, its crafter rates the customer, and the two kinds are kept
-- and averaged apart. A side that does not rate counts as DEFAULT_SCORE, and is shown as
-- such. Other players may agree or disagree with a review.
-- Reviews are first-hand only: each character tells its peers what it has itself rated,
-- and nothing passed on in someone else's name is accepted.

local Reviews = {}
ns.Reviews = Reviews

Reviews.DEFAULT_SCORE = 4
Reviews.MAX_TEXT = 90
local MAX_SENT, MAX_VOTES_SENT = 60, 120
local MAX_REPORTERS = 500
local KEEP = 180 * 86400
local CRAFTER, CUSTOMER = "C", "U"   -- what the rated player was in the order
local UP, DOWN = "+", "-"

Reviews.CRAFTER, Reviews.CUSTOMER = CRAFTER, CUSTOMER

local function mine() return ns.char().reviews end
local function myVotes() return ns.char().reviewVotes end
local function isMine(name) return ns.db.chars[name] ~= nil end

-- The review an order allows `me` to write: its key and the role rated, or nil.
function Reviews.slot(o, me)
  if not ns.Orders.rateable(o) then return nil end
  if o.cust == me then return o.id .. CRAFTER, CRAFTER, o.crafter end
  if o.crafter == me then return o.id .. CUSTOMER, CUSTOMER, o.cust end
  return nil
end

-- Makes sure every order we may rate has an entry, unrated ones as the default score.
-- Returns true when one was added.
function Reviews.ensure()
  local me, added = ns.me(), false
  for _, o in pairs(ns.Orders.all()) do
    local key, role, about = Reviews.slot(o, me)
    if key and not mine()[key] then
      mine()[key] = {
        about = about, role = role, score = 0, text = "", t = ns.now(),
        rid = o.rid, result = o.state == "D" and "D" or "F",
      }
      added = true
    end
  end
  return added
end

function Reviews.get(o)
  local key = Reviews.slot(o, ns.me())
  return key and mine()[key]
end

function Reviews.rate(o, score, text)
  Reviews.ensure()
  local r = Reviews.get(o)
  score = math.floor(tonumber(score) or 0)
  if not r or score < 1 or score > 5 then return false end
  r.score, r.text, r.t = score, ns.clip(text or "", Reviews.MAX_TEXT), ns.now()
  return true
end

-- "+" agrees with a review, "-" disagrees, nil withdraws. Not on our own reviews, nor on
-- reviews about ourselves.
function Reviews.vote(by, key, about, v)
  if isMine(by) or isMine(about) then return false end
  myVotes()[by .. "|" .. key] = (v == UP or v == DOWN) and v or nil
  return true
end

-- What this character sends: its most recent reviews as { key, review }, and its votes
-- as "+key@reviewer".
function Reviews.outgoing()
  local list = {}
  for key, r in pairs(mine()) do list[#list + 1] = { key = key, r = r } end
  table.sort(list, function(a, b)
    if a.r.t ~= b.r.t then return a.r.t > b.r.t end
    return a.key < b.key
  end)
  while #list > MAX_SENT do table.remove(list) end
  local votes = {}
  for id, v in pairs(myVotes()) do
    local by, key = id:match("^(.*)|([^|]+)$")
    votes[#votes + 1] = v .. key .. "@" .. by
  end
  table.sort(votes)
  while #votes > MAX_VOTES_SENT do table.remove(votes) end
  return list, votes
end

function Reviews.hash()
  local list, votes = Reviews.outgoing()
  if #list == 0 and #votes == 0 then return "0" end
  local parts = {}
  for _, e in ipairs(list) do parts[#parts + 1] = e.key .. e.r.score .. e.r.t end
  local s, h = table.concat(parts, ",") .. "/" .. table.concat(votes, ","), 7
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
  return h .. "." .. (#list + #votes)
end

function Reviews.reportHash(reporter)
  local r = ns.world().reviews[reporter]
  return r and r.hash or "0"
end

-- Replaces everything `reporter` has told us: reviews[key] = review, votes as sent.
-- Reviews of itself and malformed ones are dropped.
function Reviews.report(reporter, reviews, votes, hash)
  if not next(reviews) and #votes == 0 then
    ns.world().reviews[reporter] = nil
    return
  end
  if not ns.world().reviews[reporter] then
    local n = 0
    for _ in pairs(ns.world().reviews) do n = n + 1 end
    if n >= MAX_REPORTERS then return end
  end
  local rec = { list = {}, votes = {}, hash = hash, t = ns.now() }
  for key, r in pairs(reviews) do
    local okRole = r.role == CRAFTER or r.role == CUSTOMER
    local okScore = type(r.score) == "number" and r.score >= 0 and r.score <= 5 and r.score == math.floor(r.score)
    if okRole and okScore and r.about ~= "" and r.about ~= reporter and key:sub(-1) == r.role then
      rec.list[key] = r
    end
  end
  for _, entry in ipairs(votes) do
    local v, key, by = entry:match("^([%+%-])([^@]+)@(.+)$")
    if v and by ~= reporter then rec.votes[by .. "|" .. key] = v end
  end
  ns.world().reviews[reporter] = rec
end

local function tally(by, key, about)
  local up, down = 0, 0
  local id = by .. "|" .. key
  for _, char in pairs(ns.db.chars) do
    local v = char.ruleset == ns.ruleset and char.reviewVotes and char.reviewVotes[id]
    if v == UP then up = up + 1 elseif v == DOWN then down = down + 1 end
  end
  for reporter, rec in pairs(ns.world().reviews) do
    -- a vote by the reviewer or by the reviewed player says nothing new
    if not isMine(reporter) and reporter ~= by and reporter ~= about then
      local v = rec.votes[id]
      if v == UP then up = up + 1 elseif v == DOWN then down = down + 1 end
    end
  end
  return up, down
end

-- Every review of `name` in one role: ours first, then the newest. Each is
-- { by, key, score (0 = unrated), text, t, rid, result, mine, up, down, myVote }.
function Reviews.about(name, role)
  local out = {}
  local function add(by, key, r, own)
    if r.about ~= name or r.role ~= role then return end
    local up, down = tally(by, key, name)
    out[#out + 1] = {
      by = by, key = key, score = r.score, text = r.text or "", t = r.t or 0, rid = r.rid,
      result = r.result, mine = own, up = up, down = down, myVote = myVotes()[by .. "|" .. key],
    }
  end
  for charName, char in pairs(ns.db.chars) do
    -- our characters on another ruleset live in another world
    if char.ruleset == ns.ruleset then
      for key, r in pairs(char.reviews or {}) do add(charName, key, r, true) end
    end
  end
  for reporter, rec in pairs(ns.world().reviews) do
    if not isMine(reporter) then
      for key, r in pairs(rec.list) do add(reporter, key, r, false) end
    end
  end
  table.sort(out, function(a, b)
    if a.mine ~= b.mine then return a.mine end
    if a.t ~= b.t then return a.t > b.t end
    return a.by .. a.key < b.by .. b.key
  end)
  return out
end

local function average(list, onlyMine)
  local sum, n, unrated = 0, 0, 0
  for _, r in ipairs(list) do
    if not onlyMine or r.mine then
      n = n + 1
      if r.score == 0 then
        sum, unrated = sum + Reviews.DEFAULT_SCORE, unrated + 1
      else
        sum = sum + r.score
      end
    end
  end
  if n == 0 then return nil, 0, 0 end
  return sum / n, n, unrated
end

-- Average score of `name` in a role, how many orders it covers, and how many of those
-- were left unrated and count as the default.
function Reviews.score(name, role) return average(Reviews.about(name, role), false) end

-- The same, over our own reviews of `name` only.
function Reviews.myScore(name, role) return average(Reviews.about(name, role), true) end

function Reviews.roleName(role) return role == CRAFTER and ns.L["工匠分"] or ns.L["顾客分"] end

-- One line: "工匠分 4.6（12 单，5 单未评按 4 分）· 你评 4.0（2 单）", or "工匠分 暂无".
function Reviews.line(name, role)
  local L = ns.L
  local avg, n, unrated = Reviews.score(name, role)
  if not avg then return Reviews.roleName(role) .. " " .. L["暂无"] end
  local text = string.format(L["%s %.1f（%d 单"], Reviews.roleName(role), avg, n)
  if unrated > 0 then
    text = text .. string.format(L["，%d 单未评按 %d 分"], unrated, Reviews.DEFAULT_SCORE)
  end
  text = text .. L["）"]
  local myAvg, myN = Reviews.myScore(name, role)
  if myAvg then text = text .. string.format(L[" · 你评 %.1f（%d 单）"], myAvg, myN) end
  return text
end

function Reviews.prune()
  local now = ns.now()
  for reporter, rec in pairs(ns.world().reviews) do
    if now - (rec.t or 0) > KEEP then ns.world().reviews[reporter] = nil end
  end
end
