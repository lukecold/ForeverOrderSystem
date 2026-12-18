local _, ns = ...

-- Every piece of text the addon shows goes through ns.L. The source text is Chinese: a
-- Chinese client (zhCN, zhTW) shows it as written, every other client, whatever its
-- language, shows the English below. A key missing here would leave Chinese on an English client; tests/locale.lua
-- fails on any.
--
-- To translate: copy enUS into a table for your client's GetLocale() code, translate the
-- values and keep the keys. Placeholders (%s, %d, %.1f) stay in the same order; \n is a
-- line break; |cffRRGGBB ... |r colours the text between.

local enUS = {
  -- General
  ["代工订单"] = "Forever Order System",
  ["规则集："] = "Ruleset: ",
  ["普通"] = "PvE", ["对战"] = "PvP", ["角色扮演"] = "RP", ["角色扮演对战"] = "RP-PvP", ["专家"] = "Hardcore", ["默认"] = "Default",
  ["%s×%d"] = "%s x%d",
  ["★%.1f(%d)"] = "%.1f/5 (%d)",
  ["金"] = "g", ["银"] = "s", ["铜"] = "c",
  ["其他"] = "Other",
  ["专业 %d"] = "Profession %d",
  ["分类 %s"] = "Category %s",
  ["，"] = ", ",
  ["："] = ": ",
  ["。"] = ".",
  [" · "] = " · ",
  ["搜索"] = "Search",
  ["档案"] = "Profile",
  ["这个客户端无法发出组队邀请。"] = "This client cannot send a party invite.",
  ["已邀请 %s 组队。"] = "Invited %s to a party.",
  ["已记录 %s 的 %d 个配方"] = "Recorded %s recipes: %d",
  ["消息过长，没有发给 %s。"] = "Message too long; not sent to %s.",
  ["点击打开窗口；/fos 也可以。"] = "Click to open the window, or type /fos.",
  ["/fos 打开窗口；/fos who <名字> 查看某人的评分和评价；/fos hello 重新联系所有人；/fos diag 检查客户端接口"] =
    "/fos opens the window; /fos who <name> shows a player's ratings and reviews; /fos hello contacts everyone again; /fos diag checks the client's APIs",
  ["诊断结果已保存（%d 行），/reload 或下线后写入存档。"] = "Diagnostics saved (%d lines); they reach the saved data on /reload or logout.",

  -- Tabs and the main window
  ["下单"] = "New order", ["我的订单"] = "My orders", ["待接订单"] = "Open orders", ["已接订单"] = "Taken orders",
  ["工匠"] = "Crafters", ["我的档案"] = "My profile", ["我的服务"] = "My services",
  ["现在没有可以接的订单。指名给你的订单、公开订单和公会订单会出现在这里。"] =
    "No orders to take right now. Orders addressed to you, public orders and guild orders show up here.",
  ["你还没有接过单。在“待接订单”里接单后，订单会移到这里。"] =
    "You have not taken any orders yet. An order you take under Open orders moves here.",
  ["从左边选一个订单。"] = "Pick an order on the left.",

  -- Order states
  ["开放"] = "Open", ["已接单"] = "Taken", ["已寄出"] = "Shipped", ["已完成"] = "Completed",
  ["已取消"] = "Cancelled", ["已拒绝"] = "Refused", ["已过期"] = "Expired", ["未核实"] = "Unverified",
  [" · 待评价"] = " - to rate", ["未完成"] = "Not completed",

  -- Order details
  ["状态："] = "Status: ", ["顾客："] = "Customer: ", ["工匠："] = "Crafter: ", ["佣金："] = "Commission: ",
  ["交付："] = "Delivery: ", ["付费邮件"] = "COD mail", ["见面交易"] = "Trade in person",
  ["可见面时间："] = "Available to meet: ", ["约定时间："] = "Meeting at: ", ["备注："] = "Note: ",
  ["下单："] = "Placed: ", ["过期："] = "Expires: ", ["我的评价："] = "My rating: ",
  ["仅顾客的公会成员可以接"] = "Only the customer's guild can take it",
  ["公开，谁都可以接"] = "Public, anyone can take it",
  ["材料：未知（客户端没有返回这个配方的材料）"] = "Reagents: unknown (the client gave none for this recipe)",
  ["材料（每件）："] = "Reagents (per item):",
  ["|cff40c040顾客自备|r"] = "|cff40c040customer brings|r",
  ["|cffaaaaaa工匠出|r"] = "|cffaaaaaacrafter brings|r",
  ["|cffaaaaaa（材料来自上次读到的专业窗口）|r"] = "|cffaaaaaa(reagents as last read from a profession window)|r",
  ["|cffff8040配方材料在下单后有变动，请和对方确认。|r"] =
    "|cffff8040The recipe's reagents changed after this order was placed; check with the other player.|r",
  ["|cffff8040未核实：这个订单由 %s 转发，不是顾客本人发来的。|r"] =
    "|cffff8040Unverified: %s passed this order on; it did not come from the customer.|r",
  ["|cffaaaaaa为什么：顾客下线后，公开订单靠其他玩家转发才能传到你这里，而转发的人可以改动甚至凭空编造订单；顾客也可能已经取消，或已被别人接走。插件只相信顾客本人发来的内容，所以要等顾客上线，由插件自动向他确认：确认是他的订单就可以接，他不认就自动删除。|r"] =
    "|cffaaaaaaWhy: once its customer logs off, a public order reaches you only through other players, who can change it or make one up, and the customer may have cancelled it or someone else taken it. The addon trusts only what the customer sends, so it waits until the customer is online and asks them: if the order is theirs you can take it, if not it is deleted.|r",
  ["正在发给对方……"] = "Sending to the other player...",
  ["|cffff8040对方还没收到最新状态（可能不在线）。到邮箱点“寄订单邮件”，或等对方上线自动同步。|r"] =
    "|cffff8040The other player does not have the latest status yet (perhaps offline). Use Mail order at a mailbox, or wait until they are online.|r",

  -- Order actions
  ["接单"] = "Take", ["拒绝"] = "Refuse", ["到付寄出"] = "Send COD", ["完成"] = "Complete", ["放弃"] = "Give up",
  ["取消订单"] = "Cancel order", ["寄订单邮件"] = "Mail order", ["密语"] = "Whisper", ["一键组队"] = "Invite",
  ["对方档案"] = "Their profile", ["交易失败"] = "Failed", ["评价此单"] = "Rate", ["修改评价"] = "Edit rating",
  ["删除"] = "Delete", ["公会"] = "Guild", ["公开"] = "Public",
  ["顾客可见面时间："] = "Customer available: ",
  ["约定见面时间（月-日 时:分，如 12-10 20:30）："] = "Meeting time (MM-DD HH:MM, e.g. 12-10 20:30):",
  ["时间格式不对，应为 月-日 时:分。"] = "That time is not valid; use MM-DD HH:MM.",
  ["[代工订单] 我接了你的订单：%s×%d"] = "[Forever Order System] I took your order: %s x%d",
  ["，约 %s 见面"] = ", meeting at %s",
  ["现在不能发密语（战斗或副本中），对方会通过插件收到接单通知。"] =
    "Cannot whisper right now (in combat or an instance); the customer still hears through the addon.",

  -- Notifications
  ["%s 接了你的订单：%s"] = "%s took your order: %s",
  ["%s 拒绝了你的订单：%s"] = "%s refused your order: %s",
  ["%s 已寄出：%s"] = "%s shipped: %s",
  ["订单已完成：%s（%s）"] = "Order completed: %s (%s)",
  ["%s 取消了订单：%s"] = "%s cancelled the order: %s",
  ["%s 放弃了订单，已重新开放：%s"] = "%s gave up the order; it is open again: %s",
  ["%s 向你下单：%s"] = "%s placed an order with you: %s",
  ["新的公会订单（你会做）：%s，来自 %s"] = "New guild order you can make: %s, from %s",
  ["新的公开订单（你会做）：%s，来自 %s"] = "New public order you can make: %s, from %s",
  ["公开订单（未核实，经 %s 转发）：%s×%d，顾客 %s 上线后才能接"] =
    "Public order (unverified, passed on by %s): %s x%d; it can be taken once %s is online",
  ["约定 %s 见面：%s×%d，对方 %s"] = "Meeting at %s: %s x%d, with %s",

  -- Mail
  ["代工订单：%s×%d"] = "Crafting order: %s x%d",
  ["[代工订单]"] = "[Crafting order]",
  ["（装了 ForeverOrderSystem 插件，打开邮箱即可自动识别这封邮件）"] =
    "(With the ForeverOrderSystem addon, opening the mailbox reads this mail in.)",
  ["请先打开邮箱。"] = "Open a mailbox first.",
  ["无法自动填写发件表单，请把 /fos diag 的输出发给作者。"] =
    "Could not fill in the mail form; please send the output of /fos diag to the author.",
  ["已填好收件人。放入成品后会自动选“付款取信”并填 %s；若没有，请手动填写。核对后点发送。"] =
    "Recipient filled in. Attach the item and COD is set to %s; if it is not, set it yourself. Check, then send.",
  ["已填好收件人：放入成品后点发送。"] = "Recipient filled in: attach the item, then send.",
  ["已填好订单邮件，点发送即可。"] = "The order mail is ready; press Send.",
  ["已寄给 %s。"] = "Mailed to %s.",
  ["从邮件读到 %d 个订单更新。"] = "Read %d order updates from your mail.",
  ["有 %d 个订单对方还没收到，可在 /fos 里点“寄订单邮件”。"] =
    "%d orders have not reached the other player; send them with Mail order in /fos.",

  -- New order page
  ["数量"] = "Quantity", ["佣金"] = "Commission", ["交付方式"] = "Delivery",
  ["付费邮件（工匠做好后到付寄给你）"] = "COD mail (crafter mails it to you)",
  ["见面交易（如附魔）"] = "Trade in person (e.g. enchants)",
  ["可见面时间"] = "Available", ["备注"] = "Note", ["发给"] = "Send to",
  ["所有人"] = "Everyone", ["同公会"] = "My guild", ["指定工匠"] = "A crafter",
  ["工匠名字"] = "Crafter's name", ["选择工匠"] = "Choose", ["排序"] = "Sort",
  ["最低价格"] = "Lowest price", ["最高评分"] = "Best rated", ["价格：每件，按你勾的材料"] = "Price per item, for the reagents you bring",
  ["收起"] = "Close", ["发布订单"] = "Post order",
  ["向工匠询问材料"] = "Ask a crafter", ["已向 %s 询问材料。"] = "Asked %s for the reagents.",
  ["会做这个配方的工匠现在都不在线。"] = "No crafter of this recipe is online.",
  ["数量应为 1-999。"] = "Quantity must be 1-999.",
  ["请填写工匠的名字（带姓，如“艾琳 铁砧”）。"] = "Enter the crafter's full name, surname included.",
  ["%s 不会这个配方（根据他同步的配方表），换一位工匠或发给所有人。"] =
    "%s cannot make this recipe (by their synced recipe list); choose another crafter or send it to everyone.",
  ["你不在公会里，或公会名单还没读到。"] = "You are not in a guild, or the guild roster has not loaded yet.",
  ["订单内容过长，无法发送。"] = "The order is too long to send.",
  ["订单已发布：%s×%d"] = "Order posted: %s x%d",
  ["工匠可能不在线：几秒后若仍未送达，到邮箱点“寄订单邮件”。"] =
    "The crafter may be offline: if it is not delivered in a few seconds, use Mail order at a mailbox.",
  ["%d 人"] = "%d crafter(s)", ["|cff808080无人|r"] = "|cff808080none|r", ["金起|r"] = "g up|r",
  ["先选专业，再选配方。“无人”表示还不知道谁会做，可以发给所有人或公会。"] =
    "Pick a profession, then a recipe. \"none\" means no known crafter yet; send it to everyone or your guild.",
  ["|cff808080没看到想要的专业或配方：要等有这个专业的角色打开过专业窗口，再经由在线的插件用户传过来。|r"] =
    "|cff808080Missing a profession or recipe? A character with that profession has to open its window first; it then passes along through online addon users.|r",
  ["还没有配方。配方不是插件自带的：装了插件的玩家打开某个专业的窗口时，插件读到这个专业的全部配方，再经由在线的插件用户一个传一个地同步过来。\n\n打开一次你自己的专业窗口，或者等有对应专业的插件用户上线后，配方就会出现。"] =
    "No recipes yet. They don't come with the addon: when an addon user opens a profession window, the addon reads all of that profession's recipes, and they pass from one online addon user to the next until they reach you.\n\nOpen one of your own profession windows, or wait for addon users who have the profession to come online.",
  ["材料（每件）。勾选你打算自备的，仅供工匠参考："] = "Reagents per item; tick the ones you bring:",
  -- Reference prices
  ["今天"] = "today", ["%d 天前"] = "%d d ago", ["%d 小时前"] = "%d h ago",
  ["|cff808080还没有参考价：在拍卖行搜一下这些材料，或用拍卖行插件扫描一次。|r"] =
    "|cff808080No reference prices yet: search the Auction House for these reagents, or scan with an auction addon.|r",
  ["材料每件约 %s"] = "reagents about %s per item", ["工匠出的约 %s"] = "the crafter's share about %s",
  ["%d 种没有价格"] = "%d without a price", ["成品 "] = "the item ", ["参考价："] = "Reference: ",
  [" |cffaaaaaa（来自工匠的专业窗口）|r"] = " |cffaaaaaa(from a crafter's profession window)|r",
  ["客户端没有返回这个配方的材料。"] = "The client gave no reagents for this recipe.",
  ["|cff40c040在线|r"] = "|cff40c040online|r", ["|cff808080离线|r"] = "|cff808080offline|r", ["离线"] = "offline",
  ["|cff808080离线，订单走邮件|r"] = "|cff808080offline, the order goes by mail|r",
  ["会做这个配方"] = "knows this recipe",
  ["|cffff4040他不会这个配方，不能指定他做|r"] = "|cffff4040does not know this recipe and cannot be named for it|r",
  ["|cffff8040不知道他会不会做|r"] = "|cffff8040not known whether they can make it|r",
  ["|cff808080他没有登记这个配方的报价，仍可下单，佣金请自己填或商量|r"] =
    "|cff808080No listed price for this recipe; you can still order and set the commission yourself|r",
  ["|cff808080他没有登记报价，仍可下单，佣金请自己填或商量|r"] =
    "|cff808080No listed prices; you can still order and set the commission yourself|r",
  ["报价："] = "Prices: ", [" |cffff8040（未核实）|r"] = " |cffff8040(unverified)|r",
  ["\n部分自备：佣金按包料价预填，可自行修改"] = "\nSome brought: all-in price filled in, edit if needed",
  ["\n|cffff8040他不接顾客自带材料的单|r"] = "\n|cffff8040Does not take orders with customer reagents|r",
  ["\n|cffff8040他不接包料的单|r"] = "\n|cffff8040Does not take orders with crafter reagents|r",
  ["已知有 %d 人会做，点“选择工匠”挑选，或直接填名字"] = "%d known crafters: use Choose, or type a name",
  ["还不知道谁会做：直接填名字"] = "No known crafter yet: type a name",
  ["|cffff8040不接这种|r"] = "|cffff8040not offered|r", ["|cff808080未报价|r"] = "|cff808080no price|r",
  ["|cff808080暂无评分|r"] = "|cff808080not rated|r",
  [" |cff40a0ff<公会>|r"] = " |cff40a0ff<Guild>|r", [" |cffff8040未核实|r"] = " |cffff8040unverified|r",
  ["自带 "] = "own ", ["包料 "] = "all-in ",

  -- Crafters page
  ["工匠名录来自装了本插件的玩家：公会在线成员会自动联系，其他人按名字添加。对方打开过专业窗口后，你就能看到他会做什么。"] =
    "Crafters are players with this addon. Online guild members are found by themselves; add others by name.",
  ["添加并联系"] = "Add", ["重新联系所有人"] = "Contact everyone", ["已向 %d 人打招呼。"] = "Contacted %d players.",
  ["移除选中"] = "Remove", ["查看档案"] = "Profile",
  ["只看在线"] = "Online only", ["只看同公会"] = "My guild only", ["只看公共工匠"] = "Public crafters only",
  [" |cffff8040[服务·未核实]|r"] = " |cffff8040[services, unverified]|r", [" |cffffd100[服务]|r"] = " |cffffd100[services]|r",
  ["%d 个配方"] = "%d recipe(s)", ["%s 的服务"] = "%s's services",
  ["|cffff8040未核实：由 %s 转发，联系上本人后自动核实。|r"] = "|cffff8040Unverified: passed on by %s; checked once the crafter is reached.|r",
  ["……另有 %d 项"] = "...and %d more",
  ["|cff808080这位工匠没有登记服务。|r"] = "|cff808080This crafter lists no services.|r",
  ["我的配方："] = "My recipes: ", ["我的配方：还没有记录。打开一次专业窗口即可。"] = "My recipes: none recorded yet. Open a profession window once.",

  -- Ratings
  ["工匠分"] = "Crafter rating", ["顾客分"] = "Customer rating", ["暂无"] = "none yet",
  ["%s %.1f（%d 单"] = "%s %.1f (%d order(s)", ["，%d 单未评按 %d 分"] = ", %d unrated counted as %d", ["）"] = ")",
  [" · 你评 %.1f（%d 单）"] = " - yours %.1f (%d order(s))",
  ["默认 %d 分（未评价）"] = "%d by default (not rated)", ["%d 分"] = "%d / 5",
  ["不评价的订单按 %d 分计入对方的平均分。"] = "An unrated order counts as %d in their average.",
  ["提交评价"] = "Submit", ["评价 %s（%s）：%s×%d，%s"] = "Rate %s (%s): %s x%d, %s",
  ["赞成这条评价"] = "Agree", ["反对这条评价"] = "Disagree", ["撤销表态"] = "Withdraw",
  ["（我）"] = " (me)", ["工匠评价"] = "As crafter", ["顾客评价"] = "As customer", ["（%d）"] = " (%d)",
  ["由顾客在订单完成或失败后写下；没评的订单按 %d 分计，标为“默认”。只显示评价人本人发给你的评价。"] =
    "By customers, after an order is completed or fails. Unrated counts as %d (\"by default\"). First-hand reviews only.",
  ["由工匠在订单完成或失败后写下；没评的订单按 %d 分计，标为“默认”。只显示评价人本人发给你的评价。"] =
    "By crafters, after an order is completed or fails. Unrated counts as %d (\"by default\"). First-hand reviews only.",
  ["|cff40c040我|r "] = "|cff40c040me|r ", ["赞成 %d 反对 %d"] = "agree %d, disagree %d",
  ["%s 评 %s：%s\n%s，%s，%s\n%s\n赞成 %d，反对 %d%s"] = "%s on %s: %s\n%s, %s, %s\n%s\nAgree %d, disagree %d%s",
  ["（没有文字）"] = "(no text)", ["，你赞成"] = ", you agree", ["，你反对"] = ", you disagree",
  ["选一条评价查看全文，并可表示赞成或反对。"] = "Pick a review to read it whole, and to agree or disagree.",
  ["还没有作为工匠收到的评价。"] = "No reviews as a crafter yet.", ["还没有作为顾客收到的评价。"] = "No reviews as a customer yet.",

  -- The panel beside the profession window
  ["公开我的服务"] = "List my services", ["查看"] = "View",
  ["打开代工订单"] = "Open Forever Order System", ["打开代工订单（%d 个可接）"] = "Open orders: %d to take",
  ["选一个配方，在这里登记报价、查看可接的订单。"] = "Pick a recipe to list your prices and see the orders you can take.",
  ["已登记："] = "Listed: ", ["|cff808080这个配方还没有登记报价。|r"] = "|cff808080No prices listed for this recipe.|r",
  ["可接的订单（%d）"] = "Orders to take (%d)",

  -- Services window
  ["我的服务（公共工匠登记）"] = "My services (public crafter)",
  ["公开我的服务：其他插件用户能看到我愿意做哪些单、要价多少"] = "List my services: other addon users see what I make and my prices",
  ["说明"] = "Note",
  ["每个配方可以填两个价，都是每件的价格：顾客自带全部材料时的价，和你包材料时的价。空着或填 0 表示不接这种。只能登记你会做的配方。"] =
    "Prices per item: with the customer's reagents, and with yours. Leave one empty or 0 if you don't take that kind. Only recipes you know can be listed.",
  ["自带材料价"] = "Customer reagents", ["包料价"] = "Your reagents", ["保存报价"] = "Save",
  ["价格不能超过 %s。"] = "A price can be at most %s.",
  ["你不会这个配方，不能登记。"] = "You do not know this recipe, so it cannot be listed.",
  ["最多登记 %d 个配方。"] = "At most %d recipes can be listed.", ["不接这个"] = "Remove",
  ["|cff808080未登记|r"] = "|cff808080not listed|r",
  ["从左边选一个你会做的配方。"] = "Pick one of your recipes on the left.",
  ["还没有记录你的配方：先打开一次专业窗口。"] = "None of your recipes are recorded: open a profession window first.",
  ["已登记 %d 个配方。"] = "%d recipe(s) listed.",
  ["|cff40c040公开中|r：和你联系的插件用户会看到，并转告他们认识的人。"] =
    "|cff40c040Listed|r: addon users in touch with you see it and pass it on to theirs.",
  ["公开中，但还没有登记配方。"] = "Listed, but no recipe has a price yet.",
  ["|cff808080未公开|r：勾选上面的“公开我的服务”后别人才看得到。"] = "|cff808080Not listed|r: tick List my services above for others to see it.",
}

local CHINESE = { zhCN = true, zhTW = true }
local locale = GetLocale and GetLocale() or "enUS"

ns.CHINESE = CHINESE[locale] == true
-- The game's own names (professions, recipe categories) come in the client's language: only a
-- Chinese or English client's are passed on, the two languages the addon speaks.
ns.SHARES_NAMES = ns.CHINESE or locale == "enUS" or locale == "enGB"
ns.EN = enUS
ns.L = setmetatable({}, { __index = function(_, key)
  if ns.CHINESE then return key end
  return enUS[key] or key
end })
