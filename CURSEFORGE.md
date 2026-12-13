# Forever Order System

**Crafting orders between players, for WoW Forever.** Order from a crafter even while they are offline,
pick crafters by price or rating, and settle by COD mail or in person.

## Ordering

- **Every recipe, grouped like the profession window**: the window's own categories, in its order, folding
  the same way. Recipes nobody you know can make are listed too.
- **Reagents read live from the client**: tick the ones you will bring.
- **Reference prices** for the reagents and the item: what you saw at the Auction House, or what Daylight UI
  or Auctionator remembers, with the age of any price older than an hour. Never sent to anyone.
- **Send to everyone, to your guild, or to one crafter.** The crafter list shows each crafter's price for
  the reagents you bring, their rating and whether they are online, sorted by lowest price or best rating.
  Their listed price fills in the commission.
- **A crafter who cannot make the recipe**, by the recipe list they shared, cannot be named for it.
- **Delivery by COD mail, or a meeting** at the times you are available.

## Crafting

- **Right in the profession window**: a panel beside it lists your prices for the selected recipe, lets you
  change them, and shows the orders you can take for it.
- **Open orders and taken orders on separate tabs**, with counts.
- **One click takes an order**: the customer gets a whisper at once, and one more click invites them.
- **COD mail prepared for you**: recipient and amount filled in; attach the item and send.
- **Public crafters**: list the recipes you offer, with a price for the customer's reagents and one for
  yours. Only recipes you know can be listed.

## Offline orders

Orders, replies and changes of state go by in-game mail when the other player is offline. The addon fills
the mail in, and reads the other side's mail when you open the mailbox.

## Ratings

- After an order is completed, or fails once taken, each side rates the other from 1 to 5. Crafter and
  customer ratings are kept apart.
- **An unrated order counts as 4**, and every score says how many orders were unrated.
- Other players can agree or disagree with each review; your own reviews of a player come first.

## Trust

- **First-hand only**: what another player passes on is marked unverified until the addon reaches its
  author.
- **Rulesets kept apart**: PvE, PvP, RP, RP-PvP and Hardcore each keep their own crafters, listings and
  reviews.
- Nothing is held in escrow: the addon arranges orders, the trade or mail is yours.

## Commands

`/fos` opens the window (also in the minimap's addon menu) · `/fos who <name>` shows a player's ratings ·
`/fos hello` contacts everyone again.

## Languages

Simplified Chinese and English. A Chinese client shows only Chinese, every other client only English.

## Source and licence

Source, issues and translations: https://github.com/lukecold/ForeverOrderSystem
GPL-3.0-or-later. Parts adapted from ForeverCraftOrder by xpdemon (MIT).

---

# 代工订单

**《魔兽世界：无限》玩家之间的代工订单。** 工匠离线也能下单，按报价或评分挑选工匠，用付费邮件或见面交付。

## 下单

- **全部配方，和专业窗口一样分类**：按专业窗口自己的分类和顺序排列，分类同样可以折叠。还不知道谁会做的配方也会列出。
- **材料从客户端现读**：勾上你打算自备的。
- **参考价格**：材料和成品的拍卖行价格，来自你自己在拍卖行看到的，或 Daylight UI、拍卖行插件记下的；超过一小时的价格标明是多久以前的。只给你自己看，不会发给别人。
- **发给所有人、同公会，或指定一位工匠。** 工匠列表显示每人按你所带材料的报价、评分和是否在线，可按最低价格或最高评分排序；选中后佣金按他的报价自动填好。
- **根据工匠同步的配方表确定他不会的配方**，不能指定他做。
- **交付方式**：付费邮件，或约你方便的时间见面。

## 接单

- **直接在专业窗口里操作**：旁边的面板可以给选中的配方登记报价，并列出这个配方能接的订单。
- **待接订单和已接订单分开**，页签上显示数量。
- **一键接单**：顾客立即收到密语通知；再点一下就能邀请对方组队。
- **自动准备付费邮件**：收件人和金额已填好，放入成品后点发送。
- **公共工匠登记**：列出你愿意做的配方，每个配方可填“顾客自带材料价”和“包料价”。只能登记你会做的配方。

## 离线订单

对方不在线时，订单、回复和状态变化通过游戏邮件送达。插件帮你填好邮件，打开邮箱时自动读入对方的邮件。

## 评分

- 订单完成，或接单后失败，双方互评 1 到 5 分。工匠分和顾客分分开计算。
- **不评价按 4 分计**，每个分数都注明其中有几单是默认分。
- 其他玩家可以对评价表示赞成或反对；你自己写的评价排在最前面。

## 信任

- **只认第一手**：别人转发来的内容标为“未核实”，等插件联系上本人后再核实。
- **规则集互不相通**：普通、对战、角色扮演、角色扮演对战和专家各有各的工匠、登记和评价。
- 插件不托管任何物品或金币：它只负责撮合订单，交易和邮件由你自己完成。

## 命令

`/fos` 打开窗口（小地图的插件菜单里也有）· `/fos who <名字>` 查看某位玩家的评分 · `/fos hello` 重新联系所有人。

## 语言

简体中文和英文。中文客户端只显示中文，其他客户端只显示英文。

## 源码与许可协议

源码、问题反馈和翻译：https://github.com/lukecold/ForeverOrderSystem
GPL-3.0-or-later。部分代码改编自 xpdemon 的 ForeverCraftOrder（MIT 许可）。
