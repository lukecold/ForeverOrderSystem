local _, ns = ...

-- The order book. States: O open, A accepted, S shipped (by mail), D done, C cancelled by
-- the customer, R refused or failed by the crafter. `acc` is 1 once a crafter has taken
-- the order: an order that ends after that, completed or not, can be rated. Every change raises `rev`; the customer's copy
-- is the reference when two copies disagree. `pub` says who may take the order: 0 the
-- named crafter only, 1 anyone, 2 anyone in the customer's guild. Fields starting with "_" are local only.

local Orders = {}
ns.Orders = Orders

local TTL = 72 * 3600
local KEEP = 7 * 86400
local ENDED = { D = true, C = true, R = true }
-- states a crafter's message may move an order to, from the state we hold
local CRAFTER_MOVES = {
  O = { A = true, R = true, S = true, D = true },
  A = { O = true, R = true, S = true, D = true },
  S = { D = true, R = true },
}

local store

function Orders.init(tbl) store = tbl end
function Orders.all() return store end
function Orders.get(id) return store[id] end

local function newId()
  local id
  repeat id = string.format("%08x", math.random(0, 0x7fffffff)) until not store[id]
  return id
end

function Orders.create(f)
  local now = ns.now()
  local crafter = f.crafter or ""
  local o = {
    id = newId(), rev = 1, state = "O", cust = f.cust, crafter = crafter,
    pub = crafter ~= "" and 0 or (f.guild and 2 or 1), rid = f.rid, qty = f.qty or 1, tip = f.tip or 0,
    deliv = f.deliv or "M", own = f.own or {}, created = now, expires = now + TTL,
    meet = 0, digest = f.digest or 0, when = f.when or "", note = f.note or "", acc = 0,
    _t = now,
  }
  store[o.id] = o
  return o
end

function Orders.ended(o) return ENDED[o.state] == true end

-- Completed, or failed after a crafter had taken it.
function Orders.rateable(o)
  return o.crafter ~= "" and (o.state == "D" or ((o.state == "C" or o.state == "R") and o.acc == 1))
end

function Orders.expired(o) return o.state == "O" and ns.now() > o.expires end

-- The fields `action` by `actor` would change, or nil when it is not allowed.
local function step(o, action, actor, arg)
  local s = o.state
  if action == "accept" then
    if actor == o.cust or s ~= "O" or Orders.expired(o) or o._unverified then return nil end
    if o.crafter ~= "" and o.crafter ~= actor then return nil end
    return { state = "A", crafter = actor, meet = arg or 0, acc = 1 }
  elseif action == "reject" then
    if actor ~= o.crafter or o.pub ~= 0 or s ~= "O" then return nil end
    return { state = "R" }
  elseif action == "abandon" then
    if actor ~= o.crafter or s ~= "A" then return nil end
    if o.pub ~= 0 then return { state = "O", crafter = "", meet = 0, acc = 0 } end
    return { state = "R" }
  elseif action == "fail" then
    if actor ~= o.crafter or s ~= "S" then return nil end
    return { state = "R" }
  elseif action == "ship" then
    if actor ~= o.crafter or s ~= "A" then return nil end
    return { state = "S" }
  elseif action == "done" then
    if (actor ~= o.cust and actor ~= o.crafter) or (s ~= "A" and s ~= "S") then return nil end
    return { state = "D" }
  elseif action == "cancel" then
    if actor ~= o.cust or (s ~= "O" and s ~= "A") then return nil end
    return { state = "C" }
  end
  return nil
end

function Orders.can(o, action, actor) return step(o, action, actor) ~= nil end

-- A copy of the order as it would be after `action`, without changing the book.
function Orders.preview(id, action, actor, arg)
  local o = store[id]
  local changes = o and step(o, action, actor, arg)
  if not changes then return nil end
  local copy = {}
  for k, v in pairs(o) do
    if k:sub(1, 1) ~= "_" then copy[k] = v end
  end
  for k, v in pairs(changes) do copy[k] = v end
  copy.rev = o.rev + 1
  return copy
end

function Orders.apply(id, action, actor, arg)
  local o = store[id]
  local changes = o and step(o, action, actor, arg)
  if not changes then return nil end
  for k, v in pairs(changes) do o[k] = v end
  o.rev = o.rev + 1
  o._t = ns.now()
  return o
end

local function same(a, b)
  return a.state == b.state and a.crafter == b.crafter and a.meet == b.meet
end

local function replace(l, i)
  for k, v in pairs(l) do
    if k:sub(1, 1) == "_" then i[k] = v end
  end
  i._t = ns.now()
  store[i.id] = i
  return i
end

-- An order received from `sender` (whisper or mail). Returns the order now in the book
-- and what happened: "new", "updated", "stale" (nothing newer), "conflict" (our copy
-- stands and should be sent back) or nil, "rejected".
function Orders.receive(sender, i, me)
  local l = store[i.id]
  if not l then
    if sender ~= i.cust and not (sender == i.crafter and i.cust == me) then return nil, "rejected" end
    i._t = ns.now()
    store[i.id] = i
    return i, "new"
  end
  if l.cust ~= i.cust then return nil, "rejected" end

  if l._unverified then
    if sender ~= l.cust then return nil, "rejected" end
    i._t = ns.now()
    store[i.id] = i
    return i, "new"
  end
  if sender == l.cust then
    if i.rev < l.rev or (i.rev == l.rev and same(l, i)) then return l, "stale" end
    return replace(l, i), "updated"
  end

  if i.crafter ~= sender and not (i.state == "O" and l.crafter == sender) then return nil, "rejected" end
  if l.crafter ~= "" and l.crafter ~= sender then
    if l.cust == me then return l, "conflict" end
    return nil, "rejected"
  end
  if i.rev < l.rev or (i.rev == l.rev and same(l, i)) then return l, "stale" end
  local allowed = i.rev > l.rev and CRAFTER_MOVES[l.state] and CRAFTER_MOVES[l.state][i.state]
  if allowed and i.state == "O" and l.pub == 0 then allowed = false end
  if not allowed then
    l.rev = math.max(l.rev, i.rev) + 1
    l._t = ns.now()
    return l, "conflict"
  end
  l.state, l.meet, l.rev = i.state, i.meet, i.rev
  l.crafter = (i.state == "O") and "" or sender
  if i.state == "O" then l.acc = 0 elseif i.state ~= "R" or i.acc == 1 then l.acc = 1 end
  l._t = ns.now()
  return l, "updated"
end

-- A public order passed on by a third player (`via`): kept, but nobody can act on it
-- until its customer sends it in person.
function Orders.adopt(i, via)
  if store[i.id] then return nil end
  i._unverified, i._via, i._t = true, via, ns.now()
  store[i.id] = i
  return i
end

-- The other side of an order for `me`, or nil (a public order nobody took, or not ours).
function Orders.counterpart(o, me)
  if o.cust == me then return o.crafter ~= "" and o.crafter or nil end
  if o.crafter == me then return o.cust end
  return nil
end

function Orders.acked(o, peer) return ((o._ack and o._ack[peer]) or 0) >= o.rev end

function Orders.setAck(o, peer, rev)
  o._ack = o._ack or {}
  if (o._ack[peer] or 0) < rev then o._ack[peer] = rev end
end

function Orders.remove(id) store[id] = nil end

function Orders.prune()
  local now = ns.now()
  for id, o in pairs(store) do
    if o._unverified and now > o.expires then store[id] = nil end
    if (ENDED[o.state] or Orders.expired(o)) and now - math.max(o._t or 0, o.expires or 0) > KEEP then
      store[id] = nil
    end
  end
end
