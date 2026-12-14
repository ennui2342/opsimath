# Selling

Status: designed 2026-12-14, not built.

Mark has 100–200 books to sell: duplicates, and copies replaced by a
better edition. More come with every replacement. The job is to clear
them with the least effort, not to run an eBay business. Two things make
that slow by hand: pricing (what is this printing worth, in this
condition?) and the work around each listing.

The aim: **photograph a book, check what opsimath proposes, approve.**
Everything else — identifying the printing, grading condition, writing
the description, pricing, listing, cutting the price until it sells,
telling Mark what to post — is opsimath's.

Phase 2, later: valuing the whole library (see the end).

## Decisions (Mark, 2026-12-14)

- **No low-value tail.** A book worth less than the minimum isn't listed:
  it's marked for donation or a little free library. No lots, no trade-in.
- **Buy It Now only**, with Best Offer. No auctions.
- **Prices come down over time.** The goal is books out of the house.
- **Posting is a book wrap in the postbox.** Paperbacks go as Royal Mail
  Large Letters; hardbacks and thick books are handled one by one.
- **Sale books aren't the collection.** They're stock, kept apart from the
  catalogue; one that's an edition of a catalogued work links to it.
- **Built whole**, not phased (valuation aside).

## The flow

### 1. Photograph (phone)

A "Sell a book" page on the phone (opsimath over Tailscale's HTTPS, as
the barcode scanner needs). Mark takes his usual set: cover, spine,
back, the three edges of the text block, the copyright page, and any
damage. Photos upload as they're taken; the page is ready for the next
book at once. Everything after this runs in the background.

### 2. Identify (automatic)

- **ISBN:** read from the barcode on the back photo (the zxing reader the
  scanner already uses), else from the copyright page.
- **Without an ISBN** (most older paperbacks): Claude reads title,
  author, publisher, cover price and the printing line from the cover and
  copyright-page photos; opsimath searches ISFDB with them, and the cover
  matcher (opsimath-cover-compare) picks the printing whose ISFDB scan
  matches the photo.
- The result is an ISFDB publication (or Open Library edition), as when
  adding a book, so title, author, publisher, year, format, pages, cover
  artist and series come from it — and link to the work if it's in the
  catalogue.
- Not sure: the review screen shows the candidate cards, as the edition
  picker does.

### 3. Grade and describe (Claude)

Claude looks at the photos and returns:
- eBay's condition: Like New, Very Good, Good or Acceptable;
- the faults it sees — spine creases, tanned or foxed text block,
  remainder mark, price sticker, inscription, curled cover;
- anything that adds value — first printing (from the printing line),
  a signature, a notable cover artist;
- a short, plain description in Mark's style: the printing, then the
  condition, honestly.

Mark edits either if he disagrees. His corrections are kept, to tune
what Claude is told.

### 4. Price (the slow part, made quick)

eBay doesn't give ordinary developers sold prices (its sold-price API is
for approved partners), so the price comes from what opsimath can see,
shown beside it so Mark can judge:

- **Comparable listings of the same printing**, found the way bargain
  hunting finds them (ISBN, title and author, then the printing matcher
  and cover comparison), adjusted for condition.
- **Listings that went early:** the sweep records when each listing is
  first and last seen; a Buy It Now listing gone well before its end has
  usually sold. Every sale book is swept nightly, so this grows into
  rough sold prices for exactly these printings.
- **Mark's own sales:** price, days to sell, offers accepted — the best
  evidence, once there's some.
- **What adds value:** first printing, cover artist, signature.

The suggestion is a starting price and a floor (below it, donate). A book
whose starting price is under the minimum is marked for donation at
once.

### 5. Postage (automatic)

From format, pages and Claude's read of the spine width:
- **Large Letter** — up to 353 × 250 × 25 mm and 750 g, wrapped: most
  mass-market paperbacks. Postbox.
- **Small parcel** — thicker paperbacks, trade paperbacks.
- **Bespoke** — hardbacks: Mark sets it.

Postage is charged to the buyer at the class's rate (set in Settings).

### 6. Review and list

A review screen, a batch at a time: photos, printing, grade, description,
price with its evidence, postage. Mark corrects what's wrong and approves
— one book, or every book he's happy with.

Approved books are listed on eBay UK through eBay's seller API (the
Inventory API: item, offer, publish; photos through eBay's picture
service), with:
- the book's details as item specifics (author, title, publisher, year,
  format, ISBN, language, pages);
- Buy It Now at the starting price, Best Offer with automatic acceptance
  at the current price's floor and automatic decline below it;
- Mark's postage, returns and payment policies (made once, in Settings).

### 7. Cut the price until it sells

Nightly: a listing unsold for N days drops by a step (say 10% every 14
days) until it reaches the floor. A book at its floor for M days is ended
and marked for donation. The steps are settings, and a book can be held
at its price.

### 8. Sold

Every 15 minutes opsimath checks eBay for orders. A sale posts to
#opsimath — "Sold: *Norstrilia*, £8.50 — wrap it, Large Letter, to
<buyer's town>" — and joins a "To post" list with the address, ready to
copy. Mark marks it posted (opsimath tells eBay it's dispatched); if the
book is linked to a catalogued work, its copy is marked sold.

### Replacements

When Mark changes an edition and chooses "replaces" (his old copy goes),
opsimath offers to start a sale for the old copy, with the printing
already known — only the photos to take.

## What opsimath needs

- **Mark's eBay seller permission**, once: an eBay sign-in page in
  Settings grants opsimath the seller scopes (inventory, account,
  fulfilment). Its token is kept encrypted and renewed automatically.
  The developer app needs a redirect address (RuName) added in eBay's
  developer portal.
- **eBay business policies**: postage (Large Letter, small parcel),
  returns, payment. opsimath can create them once Mark has opted in.
- **An Anthropic API key**, for reading photos.
- **Postage rates and the minimum value**, in Settings.

## Model (sketch)

`SaleItem`: photos; the printing (provider and id, with a snapshot of its
details); optional links to the work and to the copy it was; condition,
faults, description; postage class; starting price, current price,
floor; status (photographed → identified → ready → listed → sold /
donated / withdrawn); eBay item, offer and listing ids; sold price and
date, order id. `SalePriceChange` records each price and why.
Comparable listings reuse `EbayListing`, with a sale item in place of a
work.

## Phase 2: valuing the library

The same pricing, run over the collection, slowly (a few books a night):
each edition's estimated value, refreshed now and then, with the
evidence. A Settings page and a spreadsheet export: what's worth selling
one by one and roughly for what, and what can go to a house clearance.
For Mark when the time comes to divest, or for his children — so they
needn't start from nothing.
