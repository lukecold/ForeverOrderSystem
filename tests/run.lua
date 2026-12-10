-- Run from the repository root: luajit tests/run.lua
-- Covers the two modules that need no game client: Codec and Orders.

local ns = {}
local clock = 1000000
function ns.now() return clock end

ns.L = setmetatable({}, { __index = function(_, k) return k end })
function ns.me() return "Me" end
function ns.clip(s, n) return s:sub(1, n) end
function ns.world() return ns.db end
function ns.char()
  local me = ns.me()
  ns.db.chars[me] = ns.db.chars[me] or { reviews = {}, reviewVotes = {} }
  return ns.db.chars[me]
end
for _, file in ipairs({ "Codec.lua", "Orders.lua", "Reviews.lua" }) do
  assert(loadfile("ForeverOrderSystem/" .. file))("ForeverOrderSystem", ns)
end
local Codec, Orders, Reviews = ns.Codec, ns.Orders, ns.Reviews

local passed = 0
local function check(cond, what)
  if not cond then error("FAILED: " .. what, 2) end
  passed = passed + 1
end

local function copy(o)
  local c = {}
  for k, v in pairs(o) do
    if k:sub(1, 1) ~= "_" then c[k] = v end
  end
  return c
end

-- Sends an order through the wire format, as the other client would receive it.
local function wire(o) return assert(Codec.decode(Codec.encode(o))) end

local function book()
  local store = {}
  Orders.init(store)
  return store
end

-- Codec

do
  book()
  local o = Orders.create({
    cust = "Ann Lee", crafter = "Bo Chen", rid = 12345, qty = 2, tip = 25000, deliv = "T",
    own = { 2589, 2592 }, digest = 77, when = "每晚 8-11 点; 周末全天", note = "50% 定金|回信\n第二行",
  })
  local line = Codec.encode(o)
  check(not line:find("\n") and not line:find("|", 1, true), "encoded line has no newline or pipe")
  check(#line <= 248, "a full order fits in an addon message with its command")
  local d = Codec.decode("some header\n" .. line .. "\n顾客：Ann Lee\n")
  check(d, "decodes from inside a mail body")
  for _, f in ipairs({ "id", "rev", "state", "cust", "crafter", "pub", "rid", "qty", "tip", "deliv", "created", "expires", "meet", "digest", "when", "note", "acc" }) do
    check(d[f] == o[f], "roundtrip of " .. f)
  end
  check(#d.own == 2 and d.own[1] == 2589 and d.own[2] == 2592, "roundtrip of own")

  check(Codec.decode("hello") == nil, "no order line")
  check(Codec.decode(line:gsub(";T;", ";Z;", 1)) == nil, "unknown delivery is refused")
  check(Codec.decode(line:sub(1, 40)) == nil, "truncated line is refused")
  check(Codec.decode(line .. ";future;fields") ~= nil, "extra trailing fields are ignored")
  local selfOrder = copy(o)
  selfOrder.crafter = selfOrder.cust
  check(Codec.decode(Codec.encode(selfOrder)) == nil, "customer cannot be the crafter")

  local a = Codec.digest({ { id = 1, n = 2 }, { id = 3, n = 4 } })
  check(a == Codec.digest({ { id = 3, n = 4 }, { id = 1, n = 2 } }), "digest ignores reagent order")
  check(a ~= Codec.digest({ { id = 1, n = 2 }, { id = 3, n = 3 } }), "digest changes with a quantity")
  check(Codec.digest(nil) == 0, "digest of unknown reagents")
end

-- Chinese names and long free text must still fit in one addon message

do
  book()
  local own = {}
  for i = 1, 10 do own[i] = 200000 + i end
  local o = Orders.create({
    cust = "独孤求败 东方不败老祖", crafter = "欧阳锋锋锋 慕容复复复", rid = 1234567, qty = 999, tip = 99999999, deliv = "T",
    own = own, digest = 2147483646, when = string.rep("晚", 15), note = string.rep("备注;", 12),
  })
  local function clip(s, n) return s:sub(1, n) end
  check(#Codec.encode(o) > 248, "the unfitted order is too long")
  check(Codec.fit(o, 248, clip), "it can be made to fit")
  check(#Codec.encode(o) <= 248 and Codec.decode(Codec.encode(o)), "and still decodes")
  check(#o.own == 10 and #o.when > 0, "free text gives way before the reagent marks")
end

-- A targeted order between two clients

do
  local custBook = book()
  local o = Orders.create({ cust = "Ann", crafter = "Bo", rid = 1, qty = 1, deliv = "M" })
  check(o.pub == 0 and o.state == "O", "targeted order starts open")
  check(Orders.apply(o.id, "accept", "Cy") == nil, "a stranger cannot accept a targeted order")
  check(Orders.apply(o.id, "ship", "Bo") == nil, "cannot ship before accepting")
  local sent = wire(o)

  local crafterBook = book()
  local got, result = Orders.receive("Ann", sent, "Bo")
  check(result == "new" and got.id == o.id, "crafter receives the new order")
  check(select(2, Orders.receive("Ann", wire(o), "Bo")) == "stale", "the same order again is stale")
  check(select(2, Orders.receive("Cy", wire(o), "Bo")) == "rejected", "a third party cannot resend it")

  local preview = Orders.preview(o.id, "accept", "Bo")
  check(preview.state == "A" and Orders.get(o.id).state == "O", "preview does not change the book")
  local accepted = Orders.apply(o.id, "accept", "Bo")
  check(accepted.state == "A" and accepted.rev == 2, "accept raises the revision")
  check(preview.rev == accepted.rev, "preview matches what apply does")
  local reply = wire(accepted)

  Orders.init(custBook)
  got, result = Orders.receive("Bo", reply, "Ann")
  check(result == "updated" and got.state == "A" and got.crafter == "Bo", "customer sees the accept")
  check(select(2, Orders.receive("Cy", reply, "Ann")) == "rejected", "another player cannot fake the accept")

  -- the customer cancels while the crafter, unaware, ships
  local cancelled = Orders.apply(o.id, "cancel", "Ann")
  check(cancelled.state == "C" and cancelled.rev == 3, "customer cancels")
  Orders.init(crafterBook)
  local shipped = wire(Orders.apply(o.id, "ship", "Bo"))
  Orders.init(custBook)
  got, result = Orders.receive("Bo", shipped, "Ann")
  check(result == "conflict" and got.state == "C" and got.rev == 4, "customer's cancel stands and outranks the ship")
  Orders.init(crafterBook)
  got, result = Orders.receive("Ann", wire(got), "Bo")
  check(result == "updated" and got.state == "C", "crafter takes the customer's copy")
  check(Orders.apply(o.id, "done", "Bo") == nil, "nothing more happens to a cancelled order")
end

-- A public order taken by two crafters at once

do
  local custBook = book()
  local o = Orders.create({ cust = "Ann", rid = 9, qty = 3, deliv = "T" })
  check(o.pub == 1 and o.crafter == "", "an order without a crafter is public")
  local sent = Codec.encode(o)

  local boBook = book()
  Orders.receive("Ann", Codec.decode(sent), "Bo")
  local boAccept = wire(Orders.apply(o.id, "accept", "Bo", 123456))
  local cyBook = book()
  Orders.receive("Ann", Codec.decode(sent), "Cy")
  local cyAccept = wire(Orders.apply(o.id, "accept", "Cy", 0))

  Orders.init(custBook)
  local got, result = Orders.receive("Bo", boAccept, "Ann")
  check(result == "updated" and got.crafter == "Bo" and got.meet == 123456, "first accept wins")
  got, result = Orders.receive("Cy", cyAccept, "Ann")
  check(result == "conflict" and got.crafter == "Bo", "second accept is turned down")
  Orders.init(cyBook)
  got, result = Orders.receive("Ann", wire(got), "Cy")
  check(result == "updated" and got.crafter == "Bo", "the late crafter learns who took it")
  check(Orders.counterpart(got, "Cy") == nil, "and is no longer part of the order")

  -- the crafter gives up: the order opens again for anyone
  Orders.init(boBook)
  local abandoned = wire(Orders.apply(o.id, "abandon", "Bo"))
  check(abandoned.state == "O" and abandoned.crafter == "", "abandoning a public order reopens it")
  Orders.init(custBook)
  got, result = Orders.receive("Bo", abandoned, "Ann")
  check(result == "updated" and got.state == "O" and got.crafter == "" and got.meet == 0, "customer sees it reopened")
end

-- Refusing, expiry, acknowledgements, pruning

do
  book()
  local o = Orders.create({ cust = "Ann", crafter = "Bo", rid = 1, qty = 1 })
  check(Orders.apply(o.id, "reject", "Bo").state == "R", "a targeted order can be refused")
  check(Orders.ended(o), "a refused order has ended")

  local p = Orders.create({ cust = "Ann", crafter = "Bo", rid = 1, qty = 1 })
  Orders.apply(p.id, "accept", "Bo")
  check(Orders.apply(p.id, "abandon", "Bo").state == "R", "abandoning a targeted order refuses it")

  local q = Orders.create({ cust = "Ann", crafter = "Bo", rid = 1, qty = 1 })
  check(not Orders.acked(q, "Bo"), "a new order is not acknowledged")
  Orders.setAck(q, "Bo", q.rev)
  check(Orders.acked(q, "Bo"), "acknowledged at its revision")
  Orders.apply(q.id, "cancel", "Ann")
  check(not Orders.acked(q, "Bo"), "a change needs a new acknowledgement")

  local r = Orders.create({ cust = "Ann", rid = 1, qty = 1 })
  clock = clock + 73 * 3600
  check(Orders.expired(r), "an open order expires after three days")
  check(Orders.apply(r.id, "accept", "Bo") == nil, "an expired order cannot be accepted")
  clock = clock + 8 * 86400
  Orders.prune()
  check(Orders.get(r.id) == nil and Orders.get(o.id) == nil, "old ended and expired orders are pruned")
end

-- Which orders can be rated

do
  book()
  local function order() return Orders.create({ cust = "Me", crafter = "Bo", rid = 5, qty = 1 }) end
  local open = order()
  check(not Orders.rateable(open), "an open order cannot be rated")
  Orders.apply(open.id, "cancel", "Me")
  check(not Orders.rateable(open), "nor one cancelled before anyone took it")
  local refused = order()
  Orders.apply(refused.id, "reject", "Bo")
  check(not Orders.rateable(refused), "nor one the crafter simply refused")

  local done = order()
  Orders.apply(done.id, "accept", "Bo")
  check(not Orders.rateable(done), "an order in progress cannot be rated")
  Orders.apply(done.id, "done", "Me")
  check(Orders.rateable(done), "a completed order can")
  local dropped = order()
  Orders.apply(dropped.id, "accept", "Bo")
  Orders.apply(dropped.id, "cancel", "Me")
  check(Orders.rateable(dropped), "so can one cancelled after it was taken")
  local unpaid = order()
  Orders.apply(unpaid.id, "accept", "Bo")
  Orders.apply(unpaid.id, "ship", "Bo")
  check(Orders.apply(unpaid.id, "fail", "Me") == nil, "only the crafter can declare a shipped order failed")
  Orders.apply(unpaid.id, "fail", "Bo")
  check(unpaid.state == "R" and Orders.rateable(unpaid), "a shipped order that failed can be rated")
  check(wire(unpaid).acc == 1, "whether an order was taken travels with it")
end

-- Ratings: one per order and side, unrated counts as the default, roles apart

do
  ns.db = { chars = {}, reviews = {} }
  book()
  local function finished(cust, crafter)
    local o = Orders.create({ cust = cust, crafter = crafter, rid = 5, qty = 1 })
    Orders.apply(o.id, "accept", crafter)
    Orders.apply(o.id, "done", cust)
    return o
  end
  local a, b, c = finished("Me", "Bo"), finished("Me", "Bo"), finished("Bo", "Me")
  check(Reviews.ensure() and not Reviews.ensure(), "each rateable order gets one entry, once")
  local avg, n, unrated = Reviews.score("Bo", Reviews.CRAFTER)
  check(avg == 4 and n == 2 and unrated == 2, "unrated orders count as 4")
  check(Reviews.rate(a, 1, "never delivered") and not Reviews.rate(a, 6, "") and not Reviews.rate(a, 0, ""), "scores are 1 to 5")
  avg, n, unrated = Reviews.score("Bo", Reviews.CRAFTER)
  check(avg == 2.5 and n == 2 and unrated == 1, "a rating replaces the default for that order only")
  avg, n = Reviews.score("Bo", Reviews.CUSTOMER)
  check(avg == 4 and n == 1, "the customer score is separate from the crafter score")
  Reviews.rate(c, 5, "paid at once")
  check(Reviews.score("Bo", Reviews.CUSTOMER) == 5 and Reviews.score("Bo", Reviews.CRAFTER) == 2.5, "rating one role leaves the other alone")
  local open = Orders.create({ cust = "Me", crafter = "Bo", rid = 5, qty = 1 })
  check(not Reviews.rate(open, 1, "x"), "an unfinished order cannot be rated")

  -- what others report, first-hand
  Reviews.report("Cy", {
    ["0000aaaaC"] = { about = "Bo", role = "C", score = 5, text = "fast", t = 50, rid = 5, result = "D" },
    ["0000bbbbC"] = { about = "Cy", role = "C", score = 5, text = "me", t = 50, rid = 5, result = "D" },
    ["0000ccccU"] = { about = "Bo", role = "C", score = 5, text = "wrong role", t = 50, rid = 5, result = "D" },
    ["0000ddddC"] = { about = "Bo", role = "C", score = 9, text = "too high", t = 50, rid = 5, result = "D" },
  }, {}, "h1")
  avg, n = Reviews.score("Bo", Reviews.CRAFTER)
  check(n == 3, "a self-review, a mismatched role and an impossible score are dropped")
  check(Reviews.score("Cy", Reviews.CRAFTER) == nil, "nobody rates themselves")
  local list = Reviews.about("Bo", Reviews.CRAFTER)
  check(list[1].mine and list[2].mine and not list[3].mine, "our own reviews come first")
  local myAvg, myN = Reviews.myScore("Bo", Reviews.CRAFTER)
  check(myAvg == 2.5 and myN == 2, "our own average of a player is kept apart")
  check(Reviews.line("Bo", Reviews.CRAFTER):find("未评按 4 分", 1, true), "the default score is stated where it is counted")

  -- agreeing and disagreeing with a review
  check(Reviews.vote("Cy", "0000aaaaC", "Bo", "-"), "we can disagree with someone's review")
  check(not Reviews.vote("Me", a.id .. "C", "Bo", "+"), "but not vote on our own")
  check(not Reviews.vote("Cy", "0000eeeeC", "Me", "-"), "nor on a review about ourselves")
  Reviews.report("Di", {}, { "+0000aaaaC@Cy", "-0000aaaaC@Cy" }, "h2")
  Reviews.report("Bo", {}, { "-0000aaaaC@Cy" }, "h3")
  Reviews.report("Cy2", {}, { "+0000aaaaC@Cy2" }, "h4")
  list = Reviews.about("Bo", Reviews.CRAFTER)
  check(list[3].up == 0 and list[3].down == 2, "one vote per player; the reviewed player's own vote is not counted")
  check(list[3].myVote == "-", "our vote is shown with the review")
  Reviews.vote("Cy", "0000aaaaC", "Bo", nil)
  check(Reviews.about("Bo", Reviews.CRAFTER)[3].down == 1, "a vote can be withdrawn")
  Reviews.report("Cy", {}, {}, "0")
  check(select(2, Reviews.score("Bo", Reviews.CRAFTER)) == 2, "an empty report withdraws a reporter's reviews")
end

print(passed .. " checks passed")
