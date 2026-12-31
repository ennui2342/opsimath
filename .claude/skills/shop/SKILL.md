---
name: shop
description: Mark is in a shop (or at a fair, or looking at someone's list) and wants to know which second-hand books to buy. Use when he types /shop, or sends photos of bookshelves, spines or a stack of books and asks what's worth getting, what's on his wishlist, or what suits his taste. Reads the spines, looks every book up in his catalogue and ISFDB with one command, and says what to get.
---

# What's worth buying here?

He's standing in the shop, on his phone. Speed matters, then a short answer
he can act on, then a conversation: prices, "3 for 2", a photo of the stack
in his hand. The first time (2026-12-30) took two and a half minutes, most of
it writing queries. Don't write queries: use the lookup.

## 1. Read the photos

Say in one line that you're looking. Then list every spine you can read, in
all the photos, before looking anything up. The same shelf is often in two
photos: list each book once. Upside-down and half-hidden spines count. Keep a
note of what you couldn't read and where it is.

One line a book, as printed on the spine:

    Title | Author | Publisher | digits of the ISBN

- **Publisher** as printed or by its logo: it's how the cover artist is found,
  as each publisher's edition has its own cover. Leave it empty if unsure.
- **ISBN digits** run together, without the check digit: `0-553-28372-3` is
  `055328372`. It pins the exact printing. On old US paperbacks
  `441-89703-125` is publisher, book and price (125 is $1.25): `044189703`.
  Some British spines have only the publisher's own number: put its prefix
  first (NEL 450, Coronet 340, Pan 330), or leave it out.
- **List every volume of a long run** (Perry Rhodan, Dumarest), by the book's
  own title, with the author only if it's shown. They're where the covers are.
  Note the number on the spine: ISFDB's can differ, and he needs the spine's.

## 2. Look them all up, once

From the project's root, all the books in one go (about 15 seconds for ten,
35 for ninety):

```sh
.claude/skills/shop/lookup <<'BOOKS'
A Passage of Stars | Alis A. Rasmussen | Bantam | 055328372
Night Walk | Bob Shaw | Corgi
BOOKS
```

It reads production and changes nothing. It prints his taste, then for each book:

- **HIS**: owned, wanted, read, his rating, and the editions he owns. It sees
  through pen names and small misreadings.
- **WISHLIST**: the covers he's hunting, his target price, and what each goes
  for on eBay.
- **BOOK**: year, series and number, award lists.
- **THIS PRINTING** (known by its ISBN), **FROM THIS PUBLISHER** (one of
  these) or **PRINTINGS** (publisher not known): cover artists. ★ is one of
  his favourites. `[HE HAS THIS ONE]`: that very printing is his.
- **AUTHOR**: how many he owns and has read, and how he rates them.
- **IN ALL**, at the end: which are on his wishlist, if any, and which numbers
  of a series are here.

`CHECK` means the match may be a different book: look at the spine again.

For books he asks about later, `lookup --books-only` leaves out his taste.
"Nothing by that title and author" is often a misread spine: look again
before saying it isn't known. If the lookup fails, say so and answer from the
photos, clear that his catalogue wasn't checked.

## 3. What makes one worth buying

1. **On his wishlist**, above all in a cover he's hunting. If this printing
   isn't one of those covers, say so.
2. **He'd love to read it**: like the authors and books he rates highly. This
   is your judgement, and what he values most: he often won't know the author.
   Say what it's like, by way of books he's rated.
3. **The cover**: he collects paperbacks for their art. A favourite artist's
   cover is worth having even if the book is poor, or he owns the book with
   another cover. Say it's for the cover.
4. **An award winner or finalist** he hasn't got, or the next in a series he
   likes.

A complete set or run is worth more than its parts, and book 3 without 1 and
2 is worth less. Authors he rates low are a no, unless for the cover. Don't
recommend a printing he has.

## 4. The answer

Short: it's read on a phone, in a shop. In this order, leaving out what's empty:

- **One line** with the verdict: anything on the wishlist? any must-buys?
- **Get these**: at most five or so (a set counts as one), best first, each with why in a sentence.
- **For the covers**: with the artist.
- **Maybe**.
- **You have these already**: only those he might pick up by mistake. Books
  marked "added" in the last few days, in a photo of a stack, are what he's
  just bought: don't tell him to put them back.
- **Couldn't read**: where they are, so he can look himself or send a closer photo.
- If he only buys one, which.

Say where a book is if it's hard to spot ("white DAW spine, second shelf").
Facts about his collection, editions and artists come from the lookup; what a
book is like comes from you. Where ISFDB gives several artists for a
publisher, or none, say to check the credit inside. Don't quote a price as
fair unless you have one to compare it with.

Then help him choose: when he gives prices or an offer, work out the best set
for the money. Nothing here adds to the catalogue: if he says he's bought
something, he adds it in opsimath, or asks you to.
