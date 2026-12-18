# Changelog

## 1.3.2

- A client in a language other than Chinese or English shows English, and no longer passes the game's
  profession and recipe-category names on in its own language; each player names them from their own
  client. An English client keeps out such names in another script that older versions send.

## 1.3.1

- The panel beside the profession window can be dragged; it keeps its spot relative to that window and
  snaps back when dropped near where it starts.
- With Glowey's Recipes' own profession window open, the panel sits beside that window.

## 1.3.0

- Reference prices on the order form: each reagent's Auction House price, the reagents' cost per item
  and the crafter's share, and the item's price when the recipe makes one. They come from your own
  Auction House searches, Daylight UI's remembered prices or Auctionator's last scan, the freshest of
  them; a price older than an hour says how old it is. Only shown to you, never sent.
- English reagent rows put the count first, so a long name cut short keeps it.

## 1.2.1

- The order page explains where recipes come from when it has none yet, or not the profession you want:
  they are read from the profession windows of players who have the profession and passed along by
  online addon users.

## 1.2.0

- Prices and the commission are entered in gold, silver and copper boxes, like the auction house.
- The panel beside the profession window stays closed once you close it, until you open the profession
  window again; with Daylight UI only its own profession window carries the panel.
- Recipes of professions you don't have are grouped by the profession window's categories too: from the
  client, or from a player who has the profession, also when they first reached you without categories.
- New screenshots, drawn with the game's interface art.

## 1.1.0

- A panel beside the game's profession window, on your own professions: open the addon from it (it shows
  how many orders you can take), list or change your prices for the selected recipe, and take the orders
  open for that recipe.
- The windows are the game's own kind: its window art, title bar and close button, insets for the lists,
  and the tabs along the window's foot. With Daylight UI they take its look, and the panel sits inside
  Daylight UI's own profession window when you use it.

## 1.0.0

- Crafting orders between players: to everyone, to your guild, or to one crafter; delivery by COD mail or
  in person; orders and replies by mail when the other player is offline.
- Every recipe grouped by the profession window's categories, with reagents read live from the client.
- Public crafters list their recipes with a price for the customer's reagents and one for their own; the
  crafter list sorts by lowest price or best rating, and the listed price fills in the commission.
- Ratings from 1 to 5 for crafters and customers, an unrated order counting as 4, with agree and disagree
  on each review.
- Simplified Chinese and English: each client shows only its own language.
