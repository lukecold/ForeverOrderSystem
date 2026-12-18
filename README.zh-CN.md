[English](README.md) · **简体中文**

# 代工订单

**下载：**[CurseForge](https://www.curseforge.com/wow/addons/foreverordersystem)（CurseForge 客户端里选“魔兽世界：无限”也能搜到并安装），或 [GitHub Releases](https://github.com/lukecold/ForeverOrderSystem/releases) 里的安装包。

《魔兽世界：无限》的玩家间代工订单。工匠离线也能下单，按报价或评分挑选工匠，用付费邮件或见面交付。不需要任何库或其他插件。

![下单](art/screenshots/zhCN-new-order.png)

*以上图片按插件自己的布局和文字绘制（tools/preview），玩家和物品是样例；游戏里的窗口使用游戏自己的美术风格。*

## 下单

- **全部配方，和专业窗口一样分类**：先选专业，再按专业窗口自己的分类和顺序排列，分类可以同样折叠。还不知道谁会做的配方也会列出。
- **材料从客户端现读**：勾上你打算自备的，工匠能看到。
- **参考价格**：材料和成品的拍卖行价格，来自你自己在拍卖行看到的，或 Daylight UI、拍卖行插件记下的；超过一小时的价格标明是多久以前的。只给你自己看，不会发给别人。
- **发给所有人、同公会，或指定一位工匠。** 工匠列表显示每人按你所带材料的报价、评分和是否在线，可按最低价格或最高评分排序；选中后佣金按他的报价自动填好。
- **根据工匠同步的配方表确定他不会的配方**，不能指定他做。
- **交付方式**：付费邮件，或约你方便的时间见面。

![选择工匠](art/screenshots/zhCN-choose-crafter.png)

## 接单

- **直接在专业窗口里操作**：专业窗口旁边的面板可以打开插件，给选中的配方登记或修改报价，并列出这个配方现在能接的订单。
- **待接订单和已接订单分开**，页签上显示数量。
- **一键接单**：顾客立即收到密语通知；再点一下就能邀请对方组队。
- **自动准备付费邮件**：收件人和金额已填好，放入成品后点发送。
- **公共工匠登记**：列出你愿意做的配方，每个配方可填“顾客自带材料价”和“包料价”。只能登记你会做的配方。

![专业窗口旁的面板](art/screenshots/zhCN-profession-panel.png)

![我的服务](art/screenshots/zhCN-services.png)

## 离线订单

对方不在线时，订单、回复和状态变化通过游戏邮件送达。插件帮你填好邮件，你只需点发送；打开邮箱时自动读入对方的邮件。

## 评分

- 订单完成，或工匠接单后失败，双方互评 1 到 5 分。工匠分和顾客分分开计算。
- **不评价按 4 分计**，每个分数都注明其中有几单是默认分。
- 其他玩家可以对评价表示赞成或反对。玩家档案里，你自己写的评价排在最前面。

![档案](art/screenshots/zhCN-profile.png)

## 信任

- **只认第一手**：订单、服务登记和评价都算作发送者本人的。别人转发来的标为“未核实”，等插件联系上本人后再核实。
- **规则集互不相通**：普通、对战、角色扮演、角色扮演对战和专家各有各的工匠、登记和评价，插件消息也不会跨规则集。
- 插件不托管任何物品或金币：它只负责撮合订单，交易和邮件由你自己完成。

## 命令

- `/fos` 打开窗口（小地图的插件菜单里也有）。
- `/fos who <名字>` 查看某位玩家的评分和评价。
- `/fos hello` 重新联系所有人。
- `/fos diag` 保存一份插件所用客户端接口的检查报告。

## 语言

简体中文和英文：中文客户端只显示中文，其他客户端只显示英文。配方、物品、专业和配方分类这些游戏自带的名字用你客户端的语言；别的玩家只有用中文或英文客户端时才会把这些名字同步过来。全部文字都在 `ForeverOrderSystem/Locale.lua` 里；要加一种语言，把英文表复制到你的客户端语言代码下，翻译各项的值即可。

## 开发

- 测试：`luajit tests/run.lua`、`luajit tests/sim.lua`（多个客户端完整走一遍流程）和 `luajit tests/locale.lua`（翻译）。
- `python3 -I tools/preview/overlaps.py` 在中文、英文和德文（代表其他语言，它们显示英文）下检查每个界面：文字重叠、文字放不下、出现另一种语言。
- `python3 tools/preview/server.py` 在 http://127.0.0.1:8765 提供界面的实时预览（直接运行插件自己的代码）；`python3 -I tools/preview/screenshot.py zhCN` 用游戏自己的界面贴图生成上面的截图，贴图需先用 `python3 -I tools/preview/fetch_art.py` 下载（不进仓库）。
- 推送 `v*` 标签会自动测试、打包，并发布到 CurseForge 和 GitHub。

## 许可协议

GPL-3.0-or-later，见 [LICENSE](LICENSE)。插件消息的发送队列和无限服角色名的处理改编自 xpdemon 的 [ForeverCraftOrder](https://github.com/xpdemon/ForeverCraftOrder)，该部分为 MIT 许可（见 [LICENSE-ForeverCraftOrder](LICENSE-ForeverCraftOrder)）。
