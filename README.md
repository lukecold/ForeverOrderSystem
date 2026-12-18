**English** · [简体中文](README.zh-CN.md)

# Forever Order System

**Download:** [CurseForge](https://www.curseforge.com/wow/addons/foreverordersystem) (also in the CurseForge app, under WoW Forever), or the zip of a
[GitHub release](https://github.com/lukecold/ForeverOrderSystem/releases).

Player-to-player crafting orders for WoW Forever. Post an order to a crafter, even one who is offline,
pick crafters by price or rating, and settle by COD mail or in person. No libraries or other addons needed.

![New order](art/screenshots/enUS-new-order.png)

*The pictures are drawn from the addon's own layout and texts (tools/preview), with sample players and
items; in game the windows wear the game's art.*

## Ordering

- **Every recipe, grouped like the profession window**: professions, then the window's own categories in
  the window's order. Categories fold the same way. Recipes nobody you know can make are listed too.
- **Reagents read live from the client**: tick the ones you will bring. The crafter sees your choice.
- **Reference prices** for the reagents and the item: what you saw at the Auction House, or what Daylight UI
  or Auctionator remembers, with the age of any price older than an hour. Never sent to anyone.
- **Send it to everyone, to your guild, or to one crafter.** The crafter list shows each crafter's price
  for the reagents you bring, their rating and whether they are online, sorted by lowest price or best
  rating. Their listed price fills in the commission.
- **A crafter who cannot make the recipe** (by the recipe list they shared) cannot be named for it.
- **Delivery by COD mail, or a meeting** with the times you are available.

![Choose a crafter](art/screenshots/enUS-choose-crafter.png)

## Crafting

- **Right in the profession window**: a panel beside it opens the addon, lists your prices for the selected
  recipe and lets you change them, and shows the orders you can take for that recipe.
- **Open orders and taken orders on separate tabs**, with counts on the tabs.
- **One click takes an order**: the customer gets a whisper at once, and one more click invites them to a
  group.
- **COD mail prepared for you**: recipient and amount filled in; you attach the item and press Send.
- **Public crafters**: list the recipes you offer, each with a price for the customer's reagents and one
  for yours. Only recipes you know can be listed.

![Beside the profession window](art/screenshots/enUS-profession-panel.png)

![Services](art/screenshots/enUS-services.png)

## Offline orders

An order, a reply or a change of state goes by in-game mail when the other player is offline. The addon
fills the mail in; you press Send. Opening the mailbox reads the other side's mail in.

## Ratings

- After an order is completed, or fails once a crafter took it, each side rates the other from 1 to 5.
  Crafter and customer ratings are kept apart.
- **An unrated order counts as 4**, and every score says how many of its orders were unrated.
- Other players can agree or disagree with a review. A player's profile lists your own reviews first.

![Profile](art/screenshots/enUS-profile.png)

## Trust

- **First-hand only**: an order, listing or review counts as coming from the player who sent it. One passed
  on by someone else is marked unverified until the addon reaches its author.
- **Rulesets kept apart**: PvE, PvP, RP, RP-PvP and Hardcore each keep their own crafters, listings and
  reviews, and addon messages never cross between them.
- Nothing is held in escrow: the addon arranges orders, the trade or mail is yours.

## Commands

- `/fos` opens the window (also in the minimap's addon menu).
- `/fos who <name>` shows a player's ratings and reviews.
- `/fos hello` contacts everyone again.
- `/fos diag` saves a report of the client APIs the addon relies on.

## Languages

Simplified Chinese and English: a Chinese client shows only Chinese, every other client only English. Names that come from the game (recipes, items, professions, recipe categories) are in your client's language; other players pass theirs on only from a Chinese or English client.
`ForeverOrderSystem/Locale.lua` holds every text; to add a language, copy its English table under your
client's locale code and translate the values.

## Development

- `luajit tests/run.lua`, `luajit tests/sim.lua` (several clients playing it through) and
  `luajit tests/locale.lua` (translations).
- `python3 -I tools/preview/overlaps.py` checks every screen, in Chinese, English and German (standing for the other languages, which show English), for overlapping
  text, text cut short and text in the wrong language.
- `python3 tools/preview/server.py` serves a live preview of the windows at http://127.0.0.1:8765, drawn
  from the addon's own code; `python3 -I tools/preview/screenshot.py enUS` writes the pictures above with
  the game's interface art, which `python3 -I tools/preview/fetch_art.py` downloads first (not committed).
- Pushing a tag `v*` tests, packages and uploads a release to CurseForge and GitHub.

## Licence

GPL-3.0-or-later. See [LICENSE](LICENSE). The addon-whisper send queue and the handling of Forever's
character names are adapted from [ForeverCraftOrder](https://github.com/xpdemon/ForeverCraftOrder) by
xpdemon, under the MIT licence ([LICENSE-ForeverCraftOrder](LICENSE-ForeverCraftOrder)).
