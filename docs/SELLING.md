# Selling

Status: built 2026-12-14; waiting on Mark's Anthropic API key and eBay
sign-in (see "What opsimath needs"). Until then a photographed book waits,
unread, and nothing is listed.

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
- **Buy It Now only.** No auctions, and no Best Offer — Mark turned it off
  on his listings to spare himself offers and messages.
- **Prices come down over time.** The goal is books out of the house.
- **Posting is a book wrap in the postbox.** Paperbacks go as Royal Mail
  Large Letters; hardbacks and thick books are handled one by one.
- **Sale books aren't the collection.** They're stock, kept apart from the
  catalogue; one that's an edition of a catalogued work links to it.
- **Built whole**, not phased (valuation aside).
- **A private seller** on eBay UK: no final value fees, so the minimum is
  only about Mark's time: £1.99 plus the buyer's postage (Mark, 2026-12-14 —
  bookshops price paperbacks at £2–4; £5 would have ruled out most of them).
- **Books already listed in the eBay app** (the ones not selling) come
  under the same price cuts: Settings → Selling → "Bring them in".
- **No returns** by default: a private seller's books are sold as
  described, and eBay's Money Back Guarantee covers one that isn't.

## The flow

### 1. Photograph (phone)

A "Sell a book" page on the phone (opsimath over Tailscale's HTTPS, as
the barcode scanner needs). Mark takes his usual set: cover, spine (a finger alongside, for scale),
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
- eBay's condition: Like New, Very Good, Good or Acceptable — and where
  the copy sits within it: worse than most at that grade (Good−), typical,
  or better (Good+), with a few words of why. The four grades are too
  coarse to price a faded spine or a sunned strip of cover (Mark,
  2026-12-20); a fault bad enough for more than a minus drops the grade;
- what each photo shows, first, so the rest is read from the right
  photo: an inside cover is placed by which way it opens (an American
  paperback's barcode is often inside the *front* cover — Fearless,
  2026-12-18, had "READ" there and Claude put it inside the back);
- the faults it sees — spine creases, a spine lean, tanned or foxed
  text block, remainder mark, price sticker, inscription, curled cover.
  The lean is its own judgement (`spine_lean`: none, slight, marked),
  read from the head and tail photos, where a leaning book shows as a
  parallelogram; a slight or marked lean always reaches the faults;
- anything that adds value — first printing (from the printing line),
  a signature, a notable cover artist;
- a short, plain description in Mark's style: the printing, then the
  condition, honestly.

Mark edits either if he disagrees. His corrections are kept, to tune
what Claude is told.

Claude won't see everything: The Pastel City's sunned strip across the
back and A Storm of Wings' faded spine were missed (2026-12-20), and
chasing every such case in the prompt never ends. So on the review page,
before listing, **saving a changed fault list reassesses the book**: in
the background, Claude looks at the photos again with his list as
complete and correct (taken as given, not added to or reworded), grades
and places it within the grade again, and rewrites the description with
every fault in it; then it's priced again from the comparables already
found. Whatever he changed himself in the same save (the grade, the
description, the price) stands. While it runs, the book page says so and
refreshes itself, the list says "being reassessed…", and it can't be
listed. The first reading stays in `reading`, the reassessment beside it
(`reading["reassessed"]`). A grade changed alone is priced again at
once, with no second look. Tried on those two books before building
it: The Pastel City went from Good (£26.99) to Acceptable (£19.99), A
Storm of Wings from Good (£31.49) to Good− (£27.99).

### 4. Price (the slow part, made quick)

eBay doesn't give ordinary developers sold prices (its sold-price API is
for approved partners), so the price comes from what opsimath can see,
shown beside it so Mark can judge:

- **Comparable listings of the same printing**, found the way bargain
  hunting finds them (ISBN, title and author, then the printing matcher
  and cover comparison), adjusted for condition: by grade, then 10% under
  for a minus within it, 5% over for a plus, as the evidence shows ("Priced
  as Good− (10% under a typical copy: faded spine)").
- **Listings that went early:** the sweep records when each listing is
  first and last seen; a Buy It Now listing gone well before its end has
  usually sold. Every sale book is swept nightly, so this grows into
  rough sold prices for exactly these printings.
- **Mark's own sales of the same printing**, in the last two years —
  what a buyer actually paid him, adjusted for condition (a sale from the
  eBay app has no grade: "vgc" in its title is Very Good, else Good). Only
  the same printing: a book's value is its printing's (Neuromancer,
  Mark, 2026-12-15). They lift the start towards what he got, no further
  than the listings' median, so one lucky sale doesn't leave a book
  unsold for months; one that sold within three weeks of listing, the
  start never goes under. With no listings at all, they price it alone.
- **What adds value:** first printing, cover artist, signature.

The suggestion is a starting price and a floor (below it, donate). A book
whose starting price is under the minimum is marked for donation at
once.

### 5. Postage (automatic)

From format, pages and Claude's read of the spine width:
- **Large Letter** — up to 353 × 250 × 25 mm wrapped: any paperback,
  mass-market or trade, up to 22 mm thick (the wrap takes about 3 mm).
  Thickness measured against Mark's finger in the spine photo (its base
  about 20 mm; Claude measured 21 mm against a ruler's 20-21) — the book
  along a finger or lying across the fingers, spine up, both count; else from
  the page count (about 0.11 mm a leaf plus the covers), not Claude's
  unaided estimate, which was 10 mm out. Near the limit, the review page
  says so.
- **Small parcel** — thicker paperbacks.
- **Bespoke** — hardbacks: Mark sets it.

Postage is charged to the buyer at the class's rate (set in Settings),
on opsimath's own Royal Mail Tracked 48 postage policies. Mark's app
listings use eBay's Simple Delivery (eBay prices postage from the parcel),
but eBay doesn't support it through its APIs — "designed for listings
created through the Seller Hub UI and is not currently supported via
API, including the Trading API" (eBay developer support; nothing since,
checked 2026-12-14). His routine is unchanged all the same: eBay UK sells
a Royal Mail label for any order awaiting dispatch, which he prints. Each
listing still sends its parcel type and estimated weight.

A Simple Delivery listing still needs a postage policy underneath it,
though the app shows none. The eight listings brought in from the app had
none, and after a few API edits eBay refused every further one ("system
error") and the app said "postage service not specified" (2026-12-14).
Giving each opsimath's own policies and a package size fixed both: Simple
Delivery stays on and overrides the policy, buyers' postage unchanged.

So Simple Delivery is set by hand, in the eBay app, and the app only
edits listings made through the Trading API: an Inventory API listing
it refuses (The Burning Dark, 2026-12-18). opsimath lists through the
Trading API, scheduled to start an hour later. Straight after approving
a batch, Mark opens each new listing in the app, chooses Simple Delivery
under postage, checks Large Letter or small parcel, and saves (saving
alone doesn't switch it); the listings then go live on the hour.
Starting one early means unpicking the schedule in the app, more taps
than it's worth, hence an hour rather than the week first tried.
Scheduling is free (eBay's fee quote for it, 2026-12-18); a listing he
doesn't get to goes live on opsimath's postage. eBay prints the label from that choice, with no correcting
it at the post office, so the size must be right when he lists: he
checks each paperback's thickness against a 22 mm slot (the book alone;
he knows what his wrap adds). Drafts, to publish from the app instead,
need eBay's Listing API, a limited release for approved developers
(2026-12-18).

Above a price, eBay switches an API listing to Simple Delivery by
itself, so only the cheaper ones need switching by hand. Neuromancer
(£20.99, 2026-12-18), The Pastel City (£23.99) and A Storm of Wings
(£27.99, both 2026-12-20) all came up on Simple Delivery untouched;
The Burning Dark (£7.99) and the books under it needed switching. The
threshold is somewhere between £7.99 and £20.99, probably £20; a book
listed in that range will show where.

### 6. Review and list

A review screen, a batch at a time: photos, printing, grade, description,
price with its evidence, postage. Mark corrects what's wrong and approves
— one book, or every book he's happy with.

Approved books are listed on eBay UK through eBay's Trading API
(AddFixedPriceItem; photos through eBay's picture service), with:
- the book's details as item specifics (author, title, publisher, year,
  format, ISBN, language, pages);
- Buy It Now at the starting price, no Best Offer;
- Mark's postage, returns and payment policies (made once, in Settings).

### 7. Cut the price until it sells

Nightly: a listing unsold for N days drops by a step (say 10% every 14
days) until it reaches the floor. A book at its floor for M days is ended
and marked for donation. The steps are settings, and a book can be held
at its price.

Each night's cuts, donations and refusals are in the morning's catalogue
digest on #opsimath, in its own "Books on eBay" section ("Hegira: £7.99 →
£6.99") — with the sales linked to the catalogue (Mark, 2026-12-15: the
first night's cuts went unannounced).

### 8. Sold

Every 15 minutes opsimath checks eBay for orders. A sale posts to
#opsimath — "Sold: *Norstrilia*, £8.50 — wrap it, Large Letter, to
<buyer's town>" — and joins a "To post" list with the address, ready to
copy. Mark prints its Royal Mail label on eBay, which marks the order
dispatched; opsimath sees that and moves the book to posted (or he taps
Posted, and opsimath tells eBay). His own catalogue copy becomes sold;
a replaced one stays replaced (below).

### The catalogue

Every book Mark sells was his, so the catalogue keeps it — a copy of its
printing's edition, shown on the edition's card as "On eBay £7.99" while
listed and "Sold £7.99" after (Mark, 2026-12-14). Linked when it's
listed (`Selling::CatalogueLink`):

- **His catalogue copy**, when he's selling the one he has (The Burning
  Dark): it becomes sold when it sells. The sale's page asks, whenever
  he has a copy of the book: "a spare" or "my catalogue copy".
- **A spare** — he keeps a better copy, of the same printing or another:
  a copy of its own, `replaced`. Of the same printing, the edition has
  two copies, his owned one first ("Owned · Spare on eBay £2.49").
- **An edition he deleted** on upgrading (before "replaces" kept them —
  Beloved Son's Pocket printing, gone for Sphere's): the edition is added
  back to the work, its copy replaced.
- **A book never catalogued** (Space Relations): the work and edition
  are added, owned until it sells.

What linking added is noted on the sale, so choosing another printing
takes it away. Past sales (the eBay app's, two years of orders — all
eBay keeps) were brought in once, 2026-12-15, the same way.

### From the catalogue

An owned edition's panel on the book page ("Owned ▾") has "Sell on
eBay", beside "Want this edition in better condition" (Mark,
2026-12-15). And when Mark changes an edition and chooses "replaces" (his
old copy goes), the replaced edition offers "sell your old copy". Either
way the camera page starts a sale with the printing already known and the
copy linked — his own copy, sold when it sells; or the replaced one. The
photos then only grade it: no second guess at the printing. A spare (he
has two copies) is switched on the sale's page. While it's being sold the
panel links to the sale instead.

## What opsimath needs

- **Mark's eBay seller permission**, once: an eBay sign-in page in
  Settings grants opsimath the seller scopes (inventory, account,
  fulfilment). Its token is kept encrypted and renewed automatically.
  The developer app needs a redirect address (RuName) added in eBay's
  developer portal.
- **eBay business policies**: postage (Large Letter, small parcel),
  returns, payment. opsimath can create them once Mark has opted in.
- **An Anthropic API key**, for reading photos — `anthropic.api_key` in
  the credentials. Billed apart from any Claude subscription; a few pence
  a book.
- **Postage rates and the minimum value**, in Settings.

## How it's built

- `SaleItem` (photos, the printing with a snapshot of its details, links
  to the work and the copy it was, what Claude read, the candidates,
  condition, faults, description, postage class, prices, eBay ids, the
  sale) and `SalePriceChange` (each price and why). Statuses:
  photographed → identified → listed → sold → posted; or donate,
  withdrawn, problem (with a note). Comparables are `EbayListing` rows
  with a `sale_item` in place of a `work`. `SellingSettings` holds the
  rules; `EbayAccount` the seller tokens (Active Record encryption).
- `Selling::Prepare` (SaleItemPrepareJob, on "Next book"): `Reader`
  (Claude, one structured call over the shrunk photos) → `Identify` →
  `Postage` → `Comparables` → `Pricer`.
- `Selling::Lister`: every listing through the Trading API — new books
  with AddFixedPriceItem (photos via the Media API; a UUID so a retried
  call can't list a book twice), price cuts and edits with
  ReviseFixedPriceItem, ending with EndFixedPriceItem — opsimath's and
  those Mark listed in the eBay app before alike.
- `Selling::Setup` (policies, location), `Selling::Import` (the app's
  listings), `Selling::Repricer` and fresh comparables (SellingNightlyJob,
  03:10), `Selling::Orders` (SellingOrdersJob, every 15 minutes).
- A timed-out connection to eBay is tried again a few times within the
  call; if a search still times out, SellingNightlyJob runs again after 5
  minutes, three runs in all, and the last failure alerts.
- Seller sign-in: `Ebay::UserAuth`, authorization code with a RuName;
  `Ebay::Environment` picks production or the sandbox (EBAY_ENVIRONMENT).
- Pages: Selling (`/sales`, with the camera at `/sales/new`), Settings →
  Selling. A replaced copy offers "sell your old copy" on its work page.

## Phase 2: valuing the library

The same pricing, run over the collection, slowly (a few books a night):
each edition's estimated value, refreshed now and then, with the
evidence. A Settings page and a spreadsheet export: what's worth selling
one by one and roughly for what, and what can go to a house clearance.
For Mark when the time comes to divest, or for his children — so they
needn't start from nothing.
