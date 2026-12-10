local _, ns = ...
local L = ns.L

-- Mail is what reaches a player who is offline. An order mail has a tag at the start of its subject
-- and the order line (Codec) as the first line of its body. The addon only fills the
-- send form in: the player reviews it, attaches items and presses Send.

local Mail = {}
ns.Mail = Mail

-- An order mail's subject starts with this tag, in the sender's language: either one marks it.
local SUBJECT_TAGS = { "[代工订单]", ns.EN["[代工订单]"] }

local function isOrderMail(subject)
  for _, tag in ipairs(SUBJECT_TAGS) do
    if subject:sub(1, #tag) == tag then return true end
  end
  return false
end
local pending   -- { id, target, subject, action } of the form we filled in last

Mail.open = false

local function try(fn, ...)
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end

local function setBody(text)
  local box = SendMailBodyEditBox
  if box and box.SetText then return pcall(box.SetText, box, text) end
  box = MailEditBox
  if box and box.SetText then return pcall(box.SetText, box, text) end
  local inner = box and box.GetEditBox and box:GetEditBox()
  if inner and inner.SetText then return pcall(inner.SetText, inner, text) end
  return false
end

-- The amount field is "send money" unless COD is selected, and the client only lets COD
-- be selected once an item is attached: the amount is written only in COD mode.
local function setCOD(copper)
  local b = SendMailCODButton
  if not (b and b.Click and b.GetChecked and SendMailMoney and MoneyInputFrame_SetCopper) then return false end
  pcall(b.Click, b)
  local ok, on = pcall(b.GetChecked, b)
  if not ok or not on then return false end
  return (pcall(MoneyInputFrame_SetCopper, SendMailMoney, copper))
end

local function summary(o)
  local lines = {
    string.format(L["代工订单：%s×%d"], ns.Recipes.name(o.rid), o.qty),
    L["顾客："] .. o.cust,
    L["佣金："] .. ns.money(o.tip),
    L["交付："] .. (o.deliv == "M" and L["付费邮件"] or L["见面交易"]),
  }
  if o.when ~= "" then lines[#lines + 1] = L["可见面时间："] .. o.when end
  if o.meet > 0 then lines[#lines + 1] = L["约定时间："] .. ns.fmtTime(o.meet) end
  if o.note ~= "" then lines[#lines + 1] = L["备注："] .. o.note end
  lines[#lines + 1] = L["（装了 ForeverOrderSystem 插件，打开邮箱即可自动识别这封邮件）"]
  return table.concat(lines, "\n")
end

-- Fills the send form with `order` for `target`. action "ship" also sets the COD amount.
local function fill(order, target, action)
  if not Mail.open then
    ns.print(ns.L["请先打开邮箱。"])
    return false
  end
  if not try(MailFrameTab_OnClick, nil, 2) and MailFrameTab2 then pcall(MailFrameTab2.Click, MailFrameTab2) end
  local subject = L["[代工订单]"] .. " " .. ns.qty(ns.clip(ns.Recipes.name(order.rid), 40), order.qty)
  local okName = SendMailNameEditBox and pcall(SendMailNameEditBox.SetText, SendMailNameEditBox, target)
  local okSubject = SendMailSubjectEditBox and pcall(SendMailSubjectEditBox.SetText, SendMailSubjectEditBox, subject)
  local okBody = setBody(ns.Codec.encode(order) .. "\n" .. summary(order))
  if not (okName and okSubject and okBody) then
    ns.print(ns.L["无法自动填写发件表单，请把 /fos diag 的输出发给作者。"])
    return false
  end
  pending = { id = order.id, target = target, subject = subject, action = action }
  if action == "ship" then
    if order.tip > 0 then
      pending.cod = order.tip
      ns.print(string.format(ns.L["已填好收件人。放入成品后会自动选“付款取信”并填 %s；若没有，请手动填写。核对后点发送。"], ns.money(order.tip)))
    else
      ns.print(ns.L["已填好收件人：放入成品后点发送。"])
    end
  else
    ns.print(ns.L["已填好订单邮件，点发送即可。"])
  end
  return true
end

-- Mails the current state of an order to its other side.
function Mail.sendOrder(o)
  local target = ns.Orders.counterpart(o, ns.me())
  if not target then return false end
  return fill(o, target, nil)
end

-- Prepares the COD mail that delivers the crafted item; the order becomes "shipped"
-- only once the mail is really sent.
function Mail.ship(o)
  local shipped = ns.Orders.preview(o.id, "ship", ns.me())
  if not shipped then return false end
  return fill(shipped, o.cust, "ship")
end

-- Orders whose other side has not received our last change, and is not about to.
function Mail.unsent()
  local me, list = ns.me(), {}
  for _, o in pairs(ns.Orders.all()) do
    local peer = ns.Orders.counterpart(o, me)
    if peer and not ns.Orders.acked(o, peer) and not ns.Comm.awaiting(o) and not ns.Orders.expired(o) then
      list[#list + 1] = o
    end
  end
  return list
end

ns.on("MAIL_SEND_INFO_UPDATE", function()
  if pending and pending.cod and setCOD(pending.cod) then pending.cod = nil end
end)

if hooksecurefunc and SendMail then
  hooksecurefunc("SendMail", function(_, subject)
    if pending then pending.sent = ns.str(subject) == pending.subject end
  end)
end

ns.on("MAIL_SEND_SUCCESS", function()
  local p = pending
  pending = nil
  if not p or not p.sent then return end
  local o = ns.Orders.get(p.id)
  if not o then return end
  if p.action == "ship" then o = ns.Orders.apply(p.id, "ship", ns.me()) or o end
  ns.Orders.setAck(o, p.target, o.rev)
  ns.print(string.format(ns.L["已寄给 %s。"], p.target))
  ns.refresh()
end)

local function scan()
  if not GetInboxNumItems or not GetInboxHeaderInfo or not GetInboxText then return end
  local found = 0
  for i = 1, GetInboxNumItems() do
    local _, _, sender, subject = GetInboxHeaderInfo(i)
    sender, subject = ns.normName(sender), ns.str(subject)
    if sender and subject and isOrderMail(subject) then
      local order = ns.Codec.decode(ns.str((GetInboxText(i))))
      if order then
        local result = ns.Comm.accept(sender, order, true)
        if result == "new" or result == "updated" then found = found + 1 end
      end
    end
  end
  if found > 0 then ns.print(string.format(ns.L["从邮件读到 %d 个订单更新。"], found)) end
end

local scanQueued
ns.on("MAIL_INBOX_UPDATE", function()
  if scanQueued then return end
  scanQueued = true
  ns.after(0.3, function()
    scanQueued = false
    scan()
  end)
end)

ns.on("MAIL_SHOW", function()
  Mail.open = true
  local n = #Mail.unsent()
  if n > 0 then
    ns.notify(string.format(ns.L["有 %d 个订单对方还没收到，可在 /fos 里点“寄订单邮件”。"], n))
  end
  ns.refresh()
end)

ns.on("MAIL_CLOSED", function()
  Mail.open = false
  pending = nil
  ns.refresh()
end)
