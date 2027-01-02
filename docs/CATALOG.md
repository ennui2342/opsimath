# Catalogue management: opsimath as the source of truth

Goodreads removed RSS (October 2026), which ended the hourly sync that
fed opsimath. The alternatives were assessed and none fits (Mark,
2026-11-02): LibraryThing has a good catalogue but a thin API, a poor
interface, and no meaningful edition handling — it expects you to type
your edition's details in rather than pick it from a list, and picking
the edition is the main thing Goodreads' catalogue was for; the others
lack the data or are closed.

So opsimath becomes the catalogue. **Goodreads stays only as a place to
read about books Mark doesn't know** (ratings, reviews) — no data flows
from it, and changes there have been frozen since the sync stopped, so
there's nothing to catch up on.

Status: **design, not built.** Settled with Mark 2026-11-02; the probe
below is the evidence the provider choice rests on.

## Priorities

1. **Catalogue management, with the emphasis on editions** — this doc.
2. **Book discovery** — later.
3. **Social** — later still. BookWyrm's decentralised model is the
   appeal: opsimath could join that network over ActivityPub. Building
   opsimath's own backend rather than running BookWyrm (Mark: *"I'd
   prefer build here, but keep the option for integration into their
   network, which is the main benefit of their architecture"*). See
   *Keeping federation possible*.

## What the Goodreads sync was doing

| Goodreads did | Now in opsimath |
|---|---|
| New wishlist books arrived (wishlist shelf) | **Add to wishlist** |
| Wishlist → to-read = "I bought it": catalogue that edition, drop the wishlist entry | **Acquire**, from a wishlist book or from scratch |
| Currently-reading / read / DNF, with dates, rating, review | **Reading log** actions |
| The catalogue an edition was picked from | **Provider search**: ISFDB + Open Library |

Opsimath's model already holds every one of these states; what's
missing is the way in:

| Goodreads shelf | opsimath |
|---|---|
| wishlist | `WishlistItem` |
| to-read | an owned `Copy`, no `Reading` yet |
| currently-reading | `Reading` `reading` |
| read / did-not-finish | `Reading` `completed` / `dnf` (append-only: rereads are new rows) |

**Status changes are catalogue management, not part of the eBay
screens** (Mark: *"changing the status of a book between
wishlist/to-read/read/dnf is logically part of catalog management"*). The
bargain-hunting pages link to the book; the book's own page is where its
state changes.

## How Mark adds books

At the desk, going through the day's purchases — the Goodreads website
routine, not a phone app (Goodreads' app never had edition picking).
**Find the work, then pick which edition is mine from its list, mostly by
cover and publisher** — not printing or date.

## The two-step model

Agreed 2026-11-02 — opsimath's existing per-field provider model, with a
new front end, rather than merging providers into one edition record up
front (Mark: *"I prefer our current model of provider data from which
fields can be chosen to merge into our record… choose an edition, then
construct the record from fields from providers for that edition"*).

### Step 0 — find the work

Search by title/author (or ISBN). Each provider returns its own work
records — an ISFDB title, an Open Library work. Records that are
evidently the same work are shown as one result carrying all of them;
nothing is merged.

### Step 1 — choose an edition

The work's editions from every provider, **one card per publisher +
cover** — Mark's own choosing criteria, and the same grouping as the
wishlist cover picker (`WishlistCoverGrouping`). Provider records go on
one card when they're evidently one edition: a shared ISBN *and* the
same cover. ISBNs alone aren't enough — Orbit's 1977, 1979 and 1985
*Birthgrave* share one ISBN across two different covers. A pre-ISBN
edition gets a card per provider record; an occasional duplicate card is
cheaper than a wrong merge. Still nothing merged: a card is a bundle of
provider records.

### Step 2 — build the record

*Since 2026-11-03 the edition is anchored to one primary printing rather
than merged across providers — see "Anchored editions: one primary
printing". The add flow itself is unchanged.*

Picking a card creates the `Edition` (and the `Work`, if new); every
provider record on the card becomes one of its `EnrichmentRecord`s, and
fields are filled through the existing machinery — `FieldApplier`, field
sources, `PendingDecision` for genuine disagreements. So an edition can
be ISFDB + Open Library the way today's are Goodreads + ISFDB, and a
provider added later attaches the same way.

**Step 2 should mostly ask nothing at add time.** Fill empty fields
automatically, apply the trust rules already in place (authoritative
ISFDB covers, the publisher authority file), and leave only real
conflicts for the review queue. Picking fields by hand per book would
mean something upstream needs fixing.

### Then: what it is to Mark

The same screen ends with the intent: **wishlist**, **own** (a `Copy`;
"to-read"), **reading**, or **read** / **DNF** (a `Reading`, with
dates, rating and review). Acquiring a wanted book retires its `Want`
(`Want#retire!`, keeping the Work) and its bargain-hunting data with it. Buying from a `/finds` listing could
pre-select the printing that listing was identified as.

## Providers

Learnt from librarium's provider registry
(`librarium-api/internal/providers/`) — and from the ISFDB adapter,
which was written for it: each provider declares **capabilities**
(search works, a work's editions, ISBN lookup), and a registry fans a
request out to the providers that have it. Opsimath's version is
work-grouped — both ISFDB (title → publications) and Open Library
(work → editions) are naturally shaped that way — where librarium's
returns a flat list of edition records and merges fields up front.

- **ISFDB** (via isfdb-adapter, already used): `/search` (title +
  author, every edition of each matched title), `/isbn/{isbn}`,
  `/isbn/{isbn}/editions`. Best for SF: bindings, cover artists,
  printings.
- **Open Library** (new): `search.json` for works,
  `/works/{id}/editions.json`, ISBN lookup, cover images. Open data;
  asks for a descriptive User-Agent and gentle request rates. The natural
  first non-SF provider (Mark).
- **Google Books** (third; designed 2026-12-30, not built): see "Google
  Books: a third provider". Good for books not out yet.
- **Goodreads**: not a provider — no API, and read-only by choice.

## The coverage probe (2026-11-02)

The question: for the books ISFDB *didn't* match by ISBN, can a title +
author search find them — in ISFDB, in Open Library — with editions to
pick from, including Mark's own? Run over every such book: 668 owned
works (a third of the 2,034 catalogued) and 88 wishlist books.

| | Owned (668) | Wishlist (88) |
|---|---|---|
| ISFDB finds the work by title + author | 369 (55%) | 31 (35%) |
| Open Library finds the work | 573 (86%) | 71 (81%) |
| **Either** | **615 (92%)** | **75 (85%)** |
| Open Library has an edition with a cover and a publisher | 532 (80%) | 60 (68%) |
| Mark's own edition (by ISBN) is in Open Library's list | 251 of 363 with an ISBN (69%) | 40 of 67 (60%) |

- **Open Library is the right second provider**, and not only for
  non-SF: it found 246 owned works ISFDB's search didn't; ISFDB found 42
  Open Library didn't. Median 8 editions per work (max 200).
- **ISFDB's search recovers much of what ISBN lookup missed** — 369 of
  the 668 — so the add flow should search both, not fall back.
- **The unfound 8% is mostly a search problem, not missing data**:
  anthologies credited to an editor (Aldiss's *Year's Best*, Derleth,
  Merril, *The Hugo Winners*), a curly apostrophe (*Cat’s Cradle*),
  retitled editions (*Aliens for Neighbors*). The search needs to match
  editors as well as authors, fold punctuation, and know alternate
  titles.
- **Books without an ISBN are fine**: 286 of the 305 such owned works
  were found by title + author.
- **74 owned books are in ISFDB under their own ISBN but unmatched** —
  every one is waiting on an `enrichment_printing_choice` in the review
  queue (103 of those pending, plus 317 field conflicts). Not a bug, but
  catalogue work the book page's edition picker is a better place for.

Probe script and cached responses are throwaway (scratchpad); the
numbers are what matter.

## Keeping federation possible

BookWyrm also separates Work and Edition and treats reviews as their own
objects, so opsimath's model lines up. Cheap to protect now: stable
public URIs for works, editions and reviews, and a clean Work/Edition
split. Not now: ActivityPub itself.

## Architecture review: aggregator → system of record (2026-11-02)

Mark asked whether the decisions so far still hold now opsimath moves
from aggregating Goodreads + ISFDB to being the system of record and
back office. Reviewed against the code and schema; agreed with Mark the
same day.

**Holds up — keep:** the Work / Edition / Copy split; the append-only
`Reading` log; per-provider `EnrichmentRecord`s with per-field
`field_sources`, where a provider only fills empty fields and every
overwrite goes to review (so Mark's edits are already safe from
providers); authority control; EDTF dates; paper_trail on Work, Edition,
Copy, Contributor, Series; the Rails monolith, Postgres, the services
layout, and the shop-lookup PWA's one-way snapshot.

**Built on aggregator-phase assumptions — change:**

1. **Backups — urgent, before data entry moves here.** Goodreads was the
   de facto backup: lost data could be rebuilt from it. Now it can't.
   Prod Postgres is on the NAS RAID over NFS (a Retain PV since the
   2026-09-06 prune incident), with no logical dump and nothing off the
   NAS — RAID covers a disk failure, not deletion, corruption, a bad
   migration or the NAS itself. Needed: nightly `pg_dump` + Active
   Storage blobs, retention, a copy off the NAS, a failure alert, one
   restore rehearsal. Infrastructure, so filed for the k8s side.
2. **The wishlist joins the catalogue.** `WishlistItem` was kept
   self-contained for two reasons (`docs/DATA_MODEL.md`): Goodreads'
   wishlist rule, and not committing to an edition before one is owned.
   The first is gone; the second is answered by putting the want on the
   *Work* — a wanted book is a `Work` with no `Copy`, plus a small want
   record (priority, notes, target price, chosen covers, buy-new
   override). Fixes the duplicated title/author, a separate add path for
   wishlist books, and "bought" being delete-one-model-create-another
   rather than adding a `Copy`.
3. **One per-work cache of provider-known editions.** The same thing —
   "the editions providers know for this work" — exists twice already
   (`WorkSiblingIsbns` for the shop app's scan matching,
   `WishlistPrinting` for bargain hunting) and the edition picker needs
   it a third time, now from ISFDB *and* Open Library. One table per
   work (provider, provider id, ISBNs, publisher, binding, date, cover,
   cover artist, cover group) serves all three. `editions` stays what's
   actually recorded; this table is the candidates.
4. **Work identifiers.** Editions have `edition_identifiers`; works have
   none — a work's identity is its title. The add flow must recognise an
   ISFDB title or an Open Library work as a book already catalogued, or
   it creates duplicates. A `work_identifiers` table mirrors
   `edition_identifiers`, and is what stable public URIs for federation
   would hang off later.
5. **Mark as a first-class source.** Values he types are `field_sources`
   `"manual"`, never re-raised as conflicts when a provider disagrees on
   the next fetch. Full paper_trail history on `Reading` (dates, rating —
   today only `private_notes`) and `Review` (today only `text`), since
   these are now entered here.

**Smaller:** the Goodreads importer, `ShelfSync`, `GoodreadsSyncState`
and `GoodreadsSyncJob` stay, dormant and labelled legacy; Goodreads ids
remain provenance. The review queue (420 pending) is more than Mark
works through; as the book page gains actions, a book's conflicts
belong on its own page rather than only in a global queue — revisit
then, not a blocker.

## Build order

Revised after the architecture review. Each step usable on its own and
checked against real data, as for bargain hunting. Steps 2–4 come before
the screens because those would otherwise be built on structures about
to change.

1. **Backups** (k8s side).
2. **Per-work known editions + work identifiers.** A refactor: the shop
   app's sibling-ISBN matching and bargain hunting's printings move onto
   the new table, verified by their output staying the same.
   **Built 2026-11-02** (the shop app's half; bargain hunting moves in
   step 4 with the wishlist): `provider_editions` and `work_identifiers`,
   filled by `Isfdb::WorkKnownEditionsRefresh` (since step 3, the
   per-provider `KnownEditionsRefresh`) for every catalogued work
   (not only owned ones); `WorkSiblingIsbns` dropped. On a production
   copy the shop app's sibling ISBNs came out identical for 2,031 of
   2,034 works — the other three each gained one printing ISFDB added
   since the old cache's last run. Found on the way:
   - ISFDB's editions list for a work also holds every omnibus and
     collection containing it, each reporting its own main title — so a
     work's ISFDB title id is taken only from its own printings (by
     ISBN). That gives 1,346 ids on 1,330 works; the only ids shared
     between works are 4 genuine omnibus cases, where the omnibus's own
     printing resolves to a novel inside it (*Peace and War* / *The
     Forever War*) — why the table isn't unique per id.
   - The omnibuses do stay in each work's known editions, as they always
     were in the shop app's ISBN index.
   - The editions call for a long-lived title (*The Lord of the Rings*,
     ~240 printings) can take over 10 s; it now gets 30.
3. **Provider registry + Open Library.** Capabilities (search works, a
   work's editions, ISBN lookup); ISFDB behind it; Open Library client;
   both filling (2); Open Library covers cached locally like ISFDB's.
   Searches run on submit, gently.
   **Built 2026-11-03:** `Providers` (registry; capabilities
   `:known_editions`, `:search_works`), `Providers::Isfdb`,
   `Providers::OpenLibrary` + `OpenLibrary::Client` (descriptive
   User-Agent, every request ≥ 1 s after the last, follows the ISBN
   redirect, paginates editions; cover URLs by cover id, which Open
   Library doesn't rate-limit, unlike ISBN-keyed ones), `Edtf.from_text`
   for Open Library's prose dates, and one `KnownEditionsRefresh` run per
   provider (per-provider due-ness in `provider_edition_refreshes`, which
   replaced step 2's two `works` columns). Covers are downloaded into
   Active Storage only when an edition is catalogued (steps 6–7). On a
   production copy, Open Library's first 30-minute run:
   - 293 works asked, 245 matched (84%); median 4 editions per work.
   - **0 of 191 works known to both providers share no ISBN** — no sign
     of a wrong Open Library match.
   - 54 works gained editions with no ISFDB ones; the shop app's index
     for owned works grew from 12,087 to 13,365 ISBNs (1,331 → 1,385
     works) — translations included, as in ISFDB's lists.
   - ~6 s per work (each ISBN lookup is two requests, misses retry up to
     three ISBNs, all paced), so the first pass over the catalogue takes
     about a week of nights; after that, monthly re-checks are ~70 works
     a night. The 30-minute budget keeps the run ahead of the 3:20
     snapshot.
   - Open Library has duplicate works (*Crossfire*: three) and duplicate
     editions (one Tor ISBN under "Tor" and "Tom Doherty Associates"),
     and 54% of editions have no format — for the add flow's grouping
     (step 6) to absorb, not to fix here.
   - Works without an ISBN aren't linked to Open Library yet — that needs
     title + author matching, which the add flow brings.
4. **The wishlist joins the catalogue.** The 339 items become Works
   (matched through the providers) with want records; bargain hunting
   and the shop app move across.
   **Built 2026-11-03.** `wants` (one per Work: priority, notes, target
   price, cover choices, buy-new override, the ISBNs it was wanted under
   as `seed_isbns`, the wishlist thumbnail, the legacy Goodreads id and
   `legacy_wishlist_item_id`); `contributors.died_date`/`life_checked_at`
   (life dates belong to the person — `Isfdb::ContributorLifeRefresh`
   replaces `WishlistAuthorRefresh`); `ebay_listings.work_id`. Bargain
   hunting reads a want's printings from its Work's ISFDB provider
   editions (`Want#printings`: physical ones), so `WishlistPrinting` and
   `WishlistPrintingRefresh` are gone; `KnownEditionsRefresh` seeds a
   wanted work's lookups from its `seed_isbns`. `Want.add!` is the one
   way to want a new book (Goodreads paths now; the add flow next). The
   nightly 2:50 job is `WishlistRefreshJob` (author life + cover
   grouping). The data migration converts in place and leaves
   `wishlist_items`/`wishlist_printings` untouched for a later drop.
   - **Matching to the catalogue:** a want joins an existing Work only
     when the item's ISBN is one of that work's *and* the short titles
     match — 6 of 340 did (*Counterweight*, *Fools*, *Voice of the
     Whirlwind*, …, all owned: upgrade hunts). ISBN alone would have
     merged 17 more wrongly: omnibus printings share ISBNs with the
     novels inside them (*The Blue World* with seven Vance works).
   - **Parity on a production copy:** for all 340, the rule, wanted
     printings, cover groups, author status, eBay listings, target price
     and cover choices are identical; Finds the same 19; the shop app
     334 wishlist entries + 6 owned works flagged wishlisted (was 340
     wishlist entries — the 6 are now the owned entry, as an owned-and-
     wanted book should be). A first version lost the author check for
     3 of the 6 (their work already had an author); fixed before deploy.
   - **Goodreads legacy:** buying a wanted book (wishlist → to-read)
     now catalogues the edition onto the want's own Work unless that
     exact edition is already catalogued — otherwise Matcher's
     title+author fallback would find the edition-less wanted Work and
     raise a reconciliation.
   - The shop app's thumbnail seeding (`MobileThumb.seed_from_snapshot`)
     is editions-only now: an older snapshot's wishlist entries are
     keyed by item ids, which aren't want ids.
5. **State changes on the book page** — reading log (started / finished
   / DNF, dates, rating, review), ownership (acquired / sold / given
   away), want (add, remove, acquire). The book page's job moves from
   reference to catalogue management.
   **Built 2026-11-03**, for books with an edition in the catalogue (the
   ~2,000 owned or read). Acquiring a *wanted* book, and logging a read
   of one, need its edition chosen first — the add flow (step 6).
   - **Reading log:** start (edition, date, own copy / library /
     borrowed); on the open read, finish (date, this read's rating,
     private notes), did not finish (date, reason), pause / resume;
     every past reading correctable, or deletable with a confirmation
     (the book's review stays). **Since 2026-12-20** the review is of
     the book, not a reading: "Your review" on the book page holds the
     book's rating and text, one per book; the first rated read sets the
     rating, and a reread's rating is that read's alone
     (`docs/DATA_MODEL.md`, "Review"). Publishing is punted. A finish before
     the start is refused. Reading and Review now keep full paper_trail
     history, not just notes and text.
   - **Copies,** under each edition card (the card itself is shared with
     the PWA, so it's untouched): add one (date, price, source,
     condition, notes), or record what became of one (sold, given away,
     lost, replaced).
   - **No "copies" in the interface** (2026-11-02, Mark): every edition
     has exactly one Copy in practice (2,055 of 2,055), so the book page
     talks only about editions. Under each card, one collapsed panel
     (`works/_edition_panel`): *This edition is* Owned / Sold / Given
     away / Lost / Replaced / Not mine (read from a library or borrowed —
     an edition with no Copy), with purchase details (`EditionHolding`,
     the Copy behind it); "Not this printing?"; and, when the book has
     another edition, *Delete this edition — added by mistake*
     (`EditionRemoval`): its readings move to an edition kept or go too,
     reviews stay with the book, queued decisions close. Getting rid of a
     book is its status, never a delete. Editions are opsimath's own
     records built from the providers' (see "The two-step model"), so a
     duplicate is deletable; the providers' records aren't touched.
   - **Wishlist:** add a book you have (an upgrade hunt), remove one —
     a wanted-only book's empty Work goes with it (`Want#retire!`, also
     what the Goodreads to-read path uses) — and a link to its bargain
     hunting.
   - **Books list:** each book's status (owned, wanted, reading, read,
     DNF) and filters by it — needed since step 4 made wanted-only books
     Works, which had put 334 of them among the owned books unmarked.
6. **Add a book** — search → work → edition cards (publisher + cover) →
   intent → step 2 enrichment.
   **Built 2026-11-03** (`/add`, "Add a book" in the header; a wanted
   book's page links to its picker as "I've got it").
   - **Search** (`AddBook::Search`): one box, title and author words
     together, or an ISBN (looked up, not searched). ISFDB and Open
     Library are asked together and their works grouped by short title
     + author surname. The providers match loosely ("hackers steven
     levy" brings back Steven Spielberg), so results are ranked by how
     many typed words are in the title (×2) and authors, and cut to 15.
     ISFDB titles whose known editions are all translations are left
     out. A book already catalogued says so — by stored provider work
     id, else by title + author — and offers "Add an edition" (or "I've
     got it" for a wanted-only book) instead of creating a duplicate.
   - **Want it** (6b): a new Work with its authors and provider work ids
     (`work_identifiers`), and a Want seeded with up to 3 ISBNs (for
     `KnownEditionsRefresh` that night) and the search cover. No
     edition.
   - **Edition cards** (`AddBook::EditionCards`): a catalogued work
     reads its `provider_editions` (no network); a new one fetches live
     (ISFDB by ISBN, else the printings the search returned; Open
     Library by every work id — OL keeps duplicate works for one book).
     ISFDB printings share a card on the same scan, or the same ISBN +
     cover artist under one publisher (DAW's *Birthgrave* is in ISFDB
     twice, once undated, with two scans of George Barr's cover); Orbit's
     1977 and 1979/85 covers, one ISBN, stay apart. An Open Library
     edition joins the ISFDB card with its ISBN only if exactly one has
     it. Other-language editions are hidden behind a link; ebook and
     audio sort last. What a page offers travels to the next request as
     a signed token (1 day), so saving needs no second lookup — a
     pre-ISBN printing couldn't be looked up again.
   - **The record** (`AddBook::Create`): the card's ISFDB record (the
     printing with a cover and a date) fills the new edition through
     `SourceRecorder`; the other providers' records are stored beside
     it and **fill only the gaps** (Open Library's cover for a printing
     ISFDB has no scan of) — never a conflict, so adding a book adds
     nothing to the review queue (verified: 420 before and after).
     Identifiers: ISBN-13/10, ISFDB pub id, Open Library edition id.
     Then a Copy ("I own a copy", on by default), and optionally a
     Reading — reading now (started today unless given), or read with
     its start date (blank means unknown), finish date and rating.
     Getting a wanted book retires its want and keeps the work.
   - **Found on the way:** `HasCoverImage.fetch_image` didn't follow
     redirects, and every Open Library cover id redirects to
     archive.org — so OL covers were silently dropped everywhere,
     including cover grouping and eBay printing identification once OL
     rows have covers (none had yet). It follows up to 3 now.
   - **"This edition is"** (2026-11-02, Mark): the add flow's ownership
     choice matches the Goodreads edition-reconciliation decision's —
     *Mine* (alongside any already owned: "add edition"), *Mine — it
     replaces my <edition>* (that one becomes Replaced: "change
     edition"), or *Not mine — read from a library / friend / elsewhere*
     ("unowned read"; the reading's source). "Relink" is Goodreads-only;
     a wrong printing on file is the book page's "Not this printing?".
   - **Barcode scanning** (2026-11-02): "Scan barcode" beside the search
     box (`barcode_scan_controller.js`, the PWA scanner's twin) reads an
     EAN-13 with the browser's `BarcodeDetector` and submits it as an
     ISBN lookup. Shown only where the browser has one (Chrome on
     Android / macOS, not Safari). Browsers only offer the camera to a
     secure page, so on the plain-HTTP internal address
     (opsimath.k8s.ecafe.org) the button goes to the same page on the
     HTTPS Tailscale address (`config.x.public_url`) with `?scan=1`,
     which opens the scanner on arrival.
   - **Not yet:** DNF from the add screen (log it on the book page);
     the review text on finishing; pre-selecting the printing from a
     `/finds` listing; editing a new work's literary form (always
     "novel" — change it on the book page later).
7. **Edition picker for existing books** — change which edition you
   own, and settle queued printing choices there.
   **Built 2026-11-03.** Every edition on the book page has "Not this
   edition?"; one with a queued `enrichment_printing_choice` also shows
   "Several printings share this ISBN. Which is yours?" (conflict
   colours). Both open the add flow's card grid for that edition
   (`EditionChangesController`, `/works/:id/editions/:id/edit`): the
   work's known editions plus the decision's own candidates, the current
   printing ("Yours now") and same-ISBN cards first.
   - **Choosing is an identity call** (`EditionChange`), like accepting a
     printing choice (`IsfdbEditionEnricher#commit_choice`): the edition
     *becomes* that printing — bibliographic fields, cover, ISBN and
     ISFDB / Open Library identifiers and records are cleared and the
     card fills it as if new (`AddBook::Create.fill`). A printing with no
     cover leaves none rather than keeping the old printing's. Copies,
     readings, Goodreads identifiers and records, and manual fields
     outside the bibliographic set stay.
   - **Queued decisions are settled first:** the printing choice
     accepted; ISFDB / Open Library field conflicts rejected as moot
     (they compared another printing). Goodreads conflicts stay.
   - **Real data (UAT):** Foundation and Earth's 7 queued printings are
     3 same-ISBN cards among 21; Fahrenheit 451's 12 are 5 — printings
     without a scan or artist stay a card each, since nothing says which
     cover they had. Each choice took one off the queue.
   - **Found on the way:** on a card holding several printings from one
     provider, the other printings were stored as that provider's
     "second" record, overwriting the chosen one — so the ISFDB
     identifier and record named different pubs. Fixed in step 6's code
     too; the one book added on prod since was unaffected.
   - Owned works' known editions arrive with the nightly refresh (none
     yet on prod: tonight's 2:40 run is the first since step 2); until a
     work has them the picker fetches from ISFDB by its ISBN.
8. Later: discovery; then federation. Reviews' route to scifipraxis is
   punted — posting to Goodreads was manual anyway, so nothing is lost.

## Anchored editions: one primary printing (design, 2026-11-03)

**Status: agreed with Mark 2026-11-03, not yet built.** Supersedes the
multi-source field merge described in "The two-step model", step 2, for
how an edition's fields are kept — not for how a book is added.

### Why

The enrichment machinery (per-provider `EnrichmentRecord`s, `FieldApplier`
planning each field, bundled `PendingDecision`s for disagreements) was
built when Goodreads was the source of truth and ISFDB the enrichment:
every disagreement needed a referee. Two things have changed.

1. **Many "conflicts" were identity conflicts in disguise.** Goodreads
   described one printing, ISFDB another (reused ISBNs, reissues), and
   merging fields across them made editions that describe no real book —
   Fahrenheit 451 with one printing's cover and another's date. Printing
   choice (2026-09) and "Not this printing?" (step 7) were already moves
   away from merging.
2. **Goodreads is gone, and ISFDB is the better data.** What's left of
   the merge model is mostly a review queue Mark can't clear without
   digging books out to check them by eye.

Mark asked the decisive question: what does all the cross-provider
reconciliation actually *gain*? Looking at what the data is used for:

| Used for | Needs | Manual work |
|---|---|---|
| Shop app: owned? which printing? another printing's barcode | the book's ISBNs, any provider | none — automatic |
| Bargain hunting, covers, new printings | ISFDB's printing list per book | none — automatic |
| Book page: the edition's cover, publisher, date, artist | one good record of the printing | one choice, at add time |
| Review queue | multi-source field merge | all 417 decisions |

The valuable part — book-level links — is automatic. The manual burden
is all in merging fields per edition. Librarium never tried this: it used
providers to identify your edition and left it there. That, plus
automatic background links, is the model.

### The model

1. **Each edition is anchored to one primary printing**: the ISFDB
   publication where ISFDB has the book, else the Open Library edition.
   With neither, the edition stands on its own — Mark's values and any
   legacy Goodreads values.
2. **The primary's fields are trusted.** Refreshes follow its link and
   update quietly — no review decisions. If ISFDB adds a cover scan or
   corrects a date, it arrives.
3. **Mark's manual values always win** (`field_sources` "manual"); no
   refresh touches them.
4. **Other providers only fill gaps**, and only when matched to the same
   printing (a unique shared ISBN, or a cross-reference id). They never
   overrule the primary and never raise a conflict; if the primary later
   gains a value, it replaces the gap-filler quietly. Useful, not
   essential (Mark).
5. **What stays manual** is only a genuine "which printing is this?" — a
   reused ISBN across covers, or the evidence below that the anchor is
   the wrong printing — and Mark can leave those until he cares about the
   book.

The edition is still opsimath's record — anchored, augmented, correctable
— not a copy of the provider's. It's narrower than "best of every
record", deliberately: that's the version that stays up to date without a
referee.

### Book-level links (automatic)

What providers know about a *book* (`work_identifiers`,
`provider_editions`) is kept by `KnownEditionsRefresh` as now, but as a
reconciliation loop rather than a one-off ISBN lookup, the same for every
provider:

1. **Gather evidence**: the book's edition ISBNs, its want's seed ISBNs,
   every ISBN any provider has already given for it, any provider ids
   already stored.
2. **Each provider identifies the book**, strongest evidence first:
   a stored id; a cross-reference id another provider recorded (Open
   Library editions often carry Goodreads ids — every edition has one —
   and ISFDB publications can carry Open Library ids; *measure the yield
   before relying on it*: ISFDB's identifier table was real but low-yield
   in September, `non_isbn_enrichment_dead_ends`); an ISBN; then title +
   author through **one shared matcher**. A provider only supplies *how
   to search*; what counts as a match lives in one place.
3. **Repeat once** when a new link appeared — a link brings ISBNs, so
   "found by Open Library" becomes "found by ISFDB".
4. **Unlinked books stay due** (weekly), so a book a provider adds later
   is picked up then; a book Mark adds that no provider has is simply
   unlinked until one does.

The shared matcher is today's ISFDB title fallback generalised: folded
short title + author surname; records with no English printing dropped
(same-titled translations); an exact full-title match preferred
(adaptations); identical English records taken together (one book
credited two ways); anything else ambiguous takes nothing. Measured on
ISFDB: 19 of 25 previously unfound, all correct (see "ISFDB by title").

New printings arrive on a book's printing list as providers add them —
worth surfacing later ("a new printing of a book you want").

### Editions follow their anchor

An edition's anchor is its provider identifier: an `isfdb` (pub id) or
`openlibrary` `EditionIdentifier`. Already true for 1,387 of 2,060
editions (ISFDB). For the rest: a unique ISBN match among the book's
`provider_editions`, else a printing choice. Once anchored, each refresh
re-applies the anchored record through `SourceRecorder` under the rules
above — fills, and quiet updates of fields the primary supplied — instead
of today's one-shot `IsfdbEditionEnricher` (ISBN-only, ISFDB-only, run
once per edition and never again).

**A cover from another provider is a stand-in** (2026-12-30): once the ISFDB
printing has its own, that replaces it, unless Mark chose the cover. Eleven
editions had kept an Open Library or Goodreads cover. A gap is filled by the
highest-ranked provider that has the field, so another differing from it
doesn't stop the fill.

**Never deleted on an empty answer** (2026-12-30): a provider that suddenly has
nothing for a book it's linked to is taken to be at fault; the book's stored
editions stay, and it's asked again.

**Never added twice** (2026-12-30): a book wanted before ISFDB lists it (added
from Open Library) is linked when a series, line or list being collected first
meets its ISFDB title, matched by full title and author.

### Authority stays shared

The publisher authority file is already provider-neutral: one preferred
name per publisher, collecting variant spellings from any source —
Goodreads, ISFDB, Open Library, Mark. That's the library norm (the
Library of Congress name authority file: one record, all its forms;
VIAF: national authority files clustered into one identity). Only the
`/settings/authorities` preview compares against ISFDB's spelling
specifically; it should take any provider's.

### Where the code is ISFDB-specific

| Area | Now | Plan |
|---|---|---|
| Edition enrichment (`IsfdbEditionEnricher`) | ISFDB-only, one-shot | generic anchored refresh; ISFDB's *rules* (publisher variants, EDTF precision) kept as its rules |
| Printing choice decisions | raw ISFDB candidates | stays ISFDB (the printing-level provider), raised by the anchoring step |
| Title fallback (`Providers::Isfdb#by_title`) | ISFDB-only | the shared matcher, every provider |
| Author alive/dead (`Isfdb::ContributorLifeRefresh`) | ISFDB-only | any provider with author dates (Open Library has them) |
| Authority preview | ISFDB's publisher | any provider's |
| Bargain hunting (`hunted_printing?`, eBay `matched_pub_ids`, cover groups) | ISFDB printings only | **kept, deliberately**: only ISFDB has bindings (A/B-format) and cover artists. Later, a provider-neutral "printing" so another source could feed it |
| Goodreads importer / `ShelfSync` | legacy | frozen; Goodreads ids stay as provenance and a cross-reference |

### The existing queue

Measured 2026-11-03 (prod copy): 417 pending — 313 ISFDB field
conflicts, all on editions already anchored to an ISFDB printing; 103
printing choices; 1 Goodreads conflict.

Every one of the 313 is held up by only 1–3 real disagreements, in four
fields; everything else in them is ISFDB filling an empty field, held
hostage by the bundle:

| Field | Real disagreements | Fills | Typical |
|---|---|---|---|
| publish_date | 283 | — | "1990" (Goodreads) → "1990-02" |
| publisher | 277 | 1 | "Littlehampton Book Services Ltd" (a distributor) → "Magnum"; "Futura Orbit" → "Orbit" |
| cover_image | 36 | 216 | (51 identical) |
| format | 9 | 1 | "paperback" → "hardcover" |
| page_count / language / cover_artist / format_detail | 0 | 310 / 290 / 230 / 128 | — |

Date disagreements by size: 221 same year (ISFDB only more precise), 27
one year, **35 two or more years** — mostly the anchor being the wrong
printing of a reused ISBN (NEL *The Dragon in the Sea* 1969 vs 1979,
Sphere *Babel-17* 1969 vs 1977).

**Policy**: ISFDB wins for anchored editions. Resolve automatically,
accepting ISFDB's values, **except** a decision whose date differs by 2+
years or whose format differs — an identity question, not a data-quality
one. Those (~40) go to Mark as "which printing is this?", reached from
the book page; the rest (~270) close. The 103 printing choices stay
Mark's, to do lazily. Before applying, re-run this breakdown on prod and
spot-check examples per field.

### Build order

1. **Queue policy**: auto-resolve the ~270, re-raise the ~40 as printing
   questions. Immediate relief, and the rule the new model enforces
   anyway.
   **Built 2026-11-06** (`ReviewQueue::IsfdbWins`, `rake
   review_queue:isfdb_wins` — dry run unless `APPLY=1`). Accepts through
   the review screen's own path; flags the rest with payload
   `identity_question` — the book page then says "ISFDB's record looks
   like a different printing: ISFDB's printing is dated 1979; yours 1970.
   Which is yours?" and links to the edition picker. UAT trial on the prod
   copy: 274 accepted, 42 flagged, 1 Goodreads rejected; 418 → 143
   pending (42 + the 101 printing choices), 3 seconds. The publisher
   authority file is empty on prod, so ISFDB's spelling is what lands.
   **Applied on prod 2026-11-06** (Mark's go-ahead; verified backup
   `tmp/opsimath-prod-pre-queue-policy-20261106-113137.dump`): 270
   accepted, 1 rejected, 42 flagged — 418 → 145 pending (42 printing
   questions + 103 printing choices).
2. **Shared matcher + reconciliation loop** for book-level links (every
   provider; cross-reference ids measured first; repeat-once; weekly
   retry for unlinked). Replaces the ISFDB-only fallback.
   **Built 2026-11-06**: `WorkMatcher` holds the rule (plus ignoring a
   leading article — Lem's "Futurological Congress" is ISFDB's "*The*
   Futurological Congress" — and name suffixes, "Kurt Vonnegut, Jr.");
   `KnownEditionsRefresh` asks each provider by id or ISBN, then — when
   that finds nothing — by its own `search_works(complete: true)`. A
   book's ISBNs include up to 5 that *other* providers gave, English
   printings of the book itself only; new ones change `queried_isbns`, so
   the book is re-asked — that's the repeat. Unlinked books are retried
   weekly for every provider (`UNLINKED_RETRY`). Open Library follows
   every stored work id (up to 4 — it keeps duplicate works). Measured on
   books each provider hadn't found: ISFDB 16/20 by title (~11s each),
   Open Library 17/20 (~3s each) — including non-SF ISFDB will never have
   (Berger's *Ways of Seeing*). **Cross-reference ids measured and
   dropped** (2026-11-07): Open Library found 3 of 30 unlinked books by
   Goodreads id (`id_goodreads`), all ordinary titles the title search
   finds anyway — not worth a step. Open Library's lists include translations; harmless — the
   picker hides them, cross ISBNs take English only, bargain hunting
   ignores Open Library.
3. **Anchored edition refresh**: primary trusted, manual wins, gap fill
   from matched secondaries; retire `IsfdbEditionEnricher`'s fetch path.
   **Built 2026-11-07** (`AnchoredRefresh`, `AnchoredRefreshJob` nightly
   at 03:30 after the printing lists; `rake anchored_refresh:plan` dry
   run / `:apply`). Reads the anchor from `provider_editions`, no network.
   Dry run on prod changed the plan in one way: **trust is per provider.**
   ISFDB anchors fill, update and replace; **Open Library anchors only
   fill** (and update what they supplied) — their replacements weren't
   better than what was there: group names for imprints ("Orbit" →
   "Little, Brown Book Group Limited"), exact-day dates ("1967" →
   "1973-08-12"), guessed formats. Metadata-cog picks are now sourced
   "manual", so the refresh never overrides a hand choice (Mark: the cog
   stays the way to finesse a field). Measured: 1,222 editions anchored to
   ISFDB, 201 anchorable by a unique ISBN (200 Open Library), 145 held,
   128 ISFDB-linked with no stored record (to look into), 367 with no
   anchor. Changes: 155 ISFDB publisher spellings ("Tor Books" → "Tor",
   "GOLLANCZ" → "Gollancz"), 10 other ISFDB fills/updates (Mirrored
   Heavens' ISFDB cover scan), ~436 Open Library fills (153 page counts,
   150 languages, 125 covers for editions with none). Each edition
   changed is one line in the 04:30 #catalogue digest.
   **First run (2026-11-08 03:30): 353 editions changed in 4 minutes.**
   Two follow-ups the same day: (a) the digest's "new printings" announced
   411 across 96 books — nearly all old printings newly *seen* by us after
   the week's lookup changes, not new to ISFDB — so only newsworthy ones
   are announced now: for a wanted book, any physical non-book-club
   printing (a new cover to hunt); otherwise one from this year or last.
   (b) the 128 "linked but no record" editions were 132 books isfdb-adapter
   won't build a printing list for — anthologies, nonfiction, magazines
   ("isbn found but not linked to a book-type title"); the provider now
   falls back to the plain ISBN lookup and stores that one publication, so
   the edition has its anchor record.
4. **Authority preview from any provider.** (Author dates stay
   ISFDB-only — Mark, 2026-11-07: the living-author rule is now a switch
   he expects to turn off; see docs/BARGAIN_HUNTING.md.)
   **Built 2026-11-08**: the `/settings/authorities` preview checks a
   provider's record of each edition — ISFDB first, then Open Library —
   and says which; not Goodreads, usually where the value came from.
5. *(Later)* Surfacing new printings; a provider-neutral printing for
   bargain hunting.
   **New printings, built 2026-11-08**: the 04:30 digest stars wanted
   books' newsworthy printings, and a bargain-hunting cover card says
   **New** for 30 days when one of its printings was announced
   (`WishlistItemView::Cover#new`, from the `new_printings` events' pub
   ids — not from when a row first landed, so this week's catch-up didn't
   make every cover "new").
   **Provider-neutral printing: deferred, deliberately.** It pays off only
   when a second source has bindings (A/B format) and cover artists, and
   none does — Open Library's formats are the guesses step 3 declined to
   trust. Reworking eBay `matched_pub_ids`, cover groups and overrides
   now would change nothing visible. Revisit if a provider with
   printing-level format and artist data is added.

## Google Books: a third provider (design, 2026-12-30)

*The provider is built (step 2); it's left out until `GOOGLE_BOOKS_API_KEY` is
set.* Mark couldn't find next year's books to put on the wishlist.
ISFDB is told of few before they're out: seven dated 2027 by the 1,011
catalogue authors it knows. None of three he tried (*And Loki in His Prison*,
*Merlin's Way*, *Forty Million Summers*) was in ISFDB or Open Library. Google
Books had all three, and all eight forthcoming books tried by title, each with
a date and a print ISBN.

### What it is

**An ordinary provider, ranked third: ISFDB, Open Library, Google.** It has
the same capabilities as Open Library and follows the same rules ("Anchored
editions"): looked up for every book, fills only what's empty, never
overrules, can be an edition's anchor when neither of the others has the
printing, and gives way to them when they do. No special role for it was
needed (Mark, questioning a narrower first design).

Measured by ISBN on 105 of Mark's editions, it had 93. For 45 with something
missing it could fill 22 of 30 covers and 21 of 35 page counts. Its dates for
older paperbacks are the weak spot: 9 of 54 years differed from ISFDB's, some
an earlier edition's (1960 for the 1974 Panther *Double Star*). Hence only
filling, as for Open Library.

### Asking it

- **By author, without quotes** (`inauthor:Ann Leckie`): the quoted form
  left out *Little Truths*, which this has 7th.
- **20 a page.** At 40 it silently drops rows (40 of 71).
- **By relevance and by newest, together**: each misses books the other has.
  Together they found all ten forthcoming books tried, one under a
  placeholder title. On ten other authors (2026-12-31) newest found four new
  books relevance didn't, and Le Guin's reissues, so a book first out years
  ago isn't counted as forthcoming (`ReleaseDate.ahead`).
- It lists volumes, not works: group them by title and author (`WorkMatcher`).
- Leave out placeholders ("New James S. A. Corey Novella #2"), translations
  and reissues from new-book announcements.
- **1,000 requests a day, renewed at 08:00 UK (midnight in California), and
  100 a minute.** Both seen in testing. Requests go a second apart. A book
  takes nearly four (254 books, 2027-01-02), so 125 a night leaves half for
  the day's searches and the 04:20 check of authors' new books. At 200 the
  first night ran out after a day of testing, and that check got nothing.
- **An ISBN doesn't say which book it is.** *He Who Shapes / The Infinity Box*
  is filed as *The Infinity Box*, and would bring every edition of that; Brenda
  Jackson's *Philip K. Dick* is filed under *The Book of Philip K. Dick*'s ISBN.
  So the book is found by title and author, and a volume found by ISBN counts
  only if one of them agrees (`:loose_isbns`).

- **A play or a study guide isn't the book.** *Dandelion Wine* has a play, a
  musical, a study guide and a curriculum unit under Bradbury's name, told
  apart only by the subtitle, so such a subtitle is kept as part of the title.
  Others are under the adapter's name with the author's second: `WorkMatcher`
  prefers records the author leads.

**Rehearsed on 47 real books (UAT, 2026-12-31):** 46 found; the one missed is
*New Worlds Quarterly 5*. No ISBN belonged to another of Mark's books. The
wrong ones were those plays and guides, and in a second sample of 20 (all
found) *Luna: Moon Rising* under *Luna: Wolf Moon*, by an ISBN Open Library has
under both: titles that differ after the colon no longer pass ISBNs on
(`WorkMatcher.same_volume?`). Of three forthcoming books, all were
found with a date, one with a cover (Google has none yet for the others).
Its publisher is sometimes the distributor ("National Geographic Books" for
Angry Robot's *Crux*), another reason it only fills gaps. The same search can
answer differently minutes apart (an ebook of *The Day It Rained Forever* came
and went), so its editions of a book will too.

**The first two nights (2027-01-01 and 02):** 254 books asked about, 251
found, 810 volumes; a sample of 30 books had no wrong one. Its page count is
sometimes a few pages for a whole novel (26 for Ballard's *Kingdom Come*), so
one under 50 and under a third of the middle one of the book's other printings
is left out, whichever provider says it (`AnchoredRefresh#plausible`).

### Covers

Saved like any other provider's. Google's terms restrict permanent copies;
Mark's decision (2026-12-30) is to keep them, as opsimath is private, for one
person, and they stand in until a better source has one.

- The thumbnail is 128px wide. A full-size one exists for about half (4 of 9
  tried); for the others Google sends a picture saying "image not available",
  as a success. Recognise that and use the thumbnail; never save it.
- **The full-size picture isn't always the cover** (2026-12-31). *Imaginary
  Communities* was added with the right cover showing and saved as a white
  page: Google's full-size "front cover" was its half-title page. Of 52 books
  with a full-size picture, about 15 had one that wasn't the thumbnail's: an
  inside page, or another edition's cover (*The Hydrogen Sonata*, *Blue
  Remembered Earth*). So a larger picture is used only if cover-compare says
  it's the thumbnail's (`HasCoverImage::SAME_PICTURE`, 0.15); if not, or it
  can't be asked, the thumbnail is.
- **A cover whose picture changes gets a new address** (`&v=`,
  `HasCoverImage.version`), as browsers keep each for a year.

### Rules for every provider

Mark, 2026-12-30: keep providers general. Nothing below names one; what's
particular to Google is only how it's asked and which pictures it sends to say
it has none, both inside `Providers::GoogleBooks`.

- **Covers of books not out yet are fetched again weekly**, whichever provider
  they came from, until three months after publication. They're often a
  publisher's holding picture, which can't be told from a design by looking,
  and its address may not change when the picture does, while the cover cache
  keeps the first one for good. The new picture replaces the old wherever it
  was saved, a wanted book's too. Never one Mark chose.
- **A stand-in cover is replaced** once a provider ranked above has one (step
  1, live), even by a whole jacket opened flat: lists show its front.

- **Placeholder titles.** A wanted book already takes ISFDB's title overnight
  (`TitleCleanup`), unless the two share no words, taken as a sign of a wrong
  link. "New James S. A. Corey Novella #2" would be stuck on that, so until
  ISFDB has the book its title follows the provider it came from, and
  placeholders aren't offered for the wishlist.
- **Books not out yet are asked about weekly**, as dates move; the wishlist
  shows the date.
- **A provider's first pass is silent**: "found in" and "new editions" are
  announced only for a provider that has already been through the catalogue.
- **An edition is announced once.** Google answers the same search differently
  minutes apart, so what a provider has *ever* listed for a book is kept
  (`ProviderEditionRefresh#seen_ids`); one that goes and comes back isn't new.
- **A nightly limit on books asked**, a setting of each provider beside its
  time limit.
- **An ISBN is passed from one provider to the others only for a book they
  haven't found.** One they know is asked for by their own id.

### New books by your authors

The morning digest's list (`NewReleases`) takes Google's as well as ISFDB's,
each book once whichever has it first. Google failing or refusing is an
alert, and so is a check that hasn't run.

### The nightly jobs (checked 2026-12-30)

Read before building, as trouble here would only show later, in the data.
**Only ISFDB, so unaffected:** eBay and bargain hunting, magazines, series,
work links, main titles, author links, image backups. **Run for every
provider, so Google joins them:** known editions, anchored refresh, cover
cache, and the phone's data.

| Job | What would go wrong | Safeguard | Step |
|---|---|---|---|
| Line, series and list wants (02:30) | A book added before ISFDB has it is **added a second time** once ISFDB does: `AddBook::Create.create_work` knows a book only by its ISFDB title, and these jobs run before the lookup that links it. Possible today for the 34 wanted books not on ISFDB | Look for a book not yet on ISFDB with that title and author first, and link it | 1 |
| Known editions (02:40) | An empty answer deletes a book's stored editions. In October 2026 Google answered every search with nothing, as a success | An empty answer never deletes a linked book's editions | 1 |
| " | One provider raising stops the rest of the job: links, series, titles, authors | Each provider on its own; the error still fails the job, at the end | 1 |
| " | Google's ISBNs change the list every book is looked up by, so ISFDB and Open Library are asked about all 2,650 at once, or by a wrongly matched ISBN | ISBNs are passed on only for a book the other hasn't found | 2 |
| " | The first pass announces 2,650 books "found in Google" in the digest | A provider's first pass is silent | 2 |
| " | More requests than the allowance | A nightly limit for each provider (200 for Google: a first pass takes two weeks) | 2 |
| Anchored refresh (03:30) | A gap is filled only when every provider agrees, so Google differing from Open Library would stop fills that work now | The highest-ranked provider that has it fills it | 1 |
| " | Stand-in covers stay for good | Replaced, as above | 1 |
| Cover cache (02:10) | Saves holding and "not available" pictures for good | Covers of books not out yet fetched again weekly; the provider says which pictures mean none | 2 |
| Phone data (03:55) | Every known ISBN of a book counts as that book, so a wrongly matched one says Mark owns something he doesn't | Title and author must both match (`WorkMatcher`), and no ISBN another book already has | 2 |
| New releases (04:20) | Known by ISFDB title, so a book is announced twice | Matched by title and author as well | 4 |

**Time.** The lookups took 2.4 minutes on 2026-12-30, but their limits (15
minutes for ISFDB, 30 for Open Library) already add up to 03:25, five minutes
before the anchored refresh. Open Library's is now 20 and Google's 10. (Not at the
same time: each holds every book in memory, and the worker hasn't room for three.)

### Considered

- **Apple Books**: 7 of the 8 by title and better by author, but no print
  ISBN; Google does the job alone once asked properly.
- **Library of Congress**: open, with print ISBNs, but 3 of the 8 and only a
  year.

### Build order

1. The nightly jobs made safe for a third provider (step 1 in the table).
2. The provider: client, search, a book's editions, saved covers.
3. Forthcoming books first when searching an author; dates on the wishlist.
   **Built 2026-12-31.** An author's name typed in Add a book also asks for
   their newest (`:newest_by`, one more request); their own books come before
   those about them, and the ones not out yet first, soonest first. Of titles that match equally, one that is just the words
   typed comes first (*Little Truths* was sixth, below *Big Little Truths*).
   "Out 16 Feb 2027" replaces "Buy new" on the wishlist, and is on the book's
   page. `ForthcomingTitles` (in the 02:40 job, after ISFDB's titles) is the
   renaming rule above: only when the ISBN it was wanted by has a new title and
   nothing of that provider's has the old one.
4. The nightly author check, and its alerts.
   **Built 2026-12-31**: `ForthcomingBooks`, in the 04:20 job after ISFDB's new
   releases, so its finds head the 04:30 digest, each linked to Add a book.
   Every living author in the catalogue (771) is asked about weekly, a seventh
   a night: about 110 requests. News is a book in English, by that author's
   whole name, that no provider knows to have been out before, and that isn't
   in the catalogue or announced, whichever provider told of it
   (`NewReleases.known?`, which ISFDB's use too). On 87 authors' real answers:
   16 books dated ahead, 8 of them news and all right; the rest were three by
   other people and five reissues. Every author failing, or no allowance left
   at all, fails the job, which alerts.

## ISFDB by title when there's no ISBN (2026-11-03)

Mark wanted *The Fifth Head of Cerberus*; its bargain page said ISFDB
had no printings. His copy (Gollancz 2004) has only a Goodreads id, and a
want added from the book page has no seed ISBNs, so the refresh had
nothing to ask ISFDB with — though ISFDB lists 21 printings (title 1957).
`Providers::Isfdb#known_editions` now falls back, when no ISBN resolves,
to a title + author search: the one ISFDB title whose folded short title
and author surname match — none or several and it takes nothing — with
the printings the search lists for it (an ISBN lookup from one of them
wandered into the series: Calder's *Dead Boys* pulled in *Dead Girls*).
ISFDB often keeps several records under one title and author —
translations that kept the title (*Lexicon* in German and Dutch),
adaptations (*Kindred: A Graphic Novel Adaptation*), the same book
credited two ways (Brian / Brian M. Stableford's *The Paradise Game*) — so
records with no English printing are dropped, an exact full-title match
is preferred, and identical English records are taken together. The
adapter's search `limit` counts rows, not titles: at 60, *The Dragon in
the Sea* was cut off entirely, so the fallback asks for 500 (and Add a
book's search for 300).

On a 25-book sample of works ISFDB hadn't found by ISBN: 19 found, all
correctly (~9s each). The 6 left are right to be left: an NEL split
volume ISFDB doesn't record (*The Past Through Tomorrow: Vol. 2* — it
must not take Vol. 1), two editor-credited anthologies the search doesn't
surface, two non-fiction books outside ISFDB, and one Goodreads
mis-import (sheet music, "DAYS OF GLORY CONCERT BAND/HARMONIE/FANFARE",
for Stableford's *The Days of Glory*). Works found empty before this are re-asked on
the next run (`TITLE_FALLBACK_SINCE`), then weekly as usual.

Wanting a book (book page, or "Want it" in Add a book) now runs
`WantPrintingsJob` straight away: its printings fetched and covers
grouped, so the bargain page fills in within a minute, not overnight.

## ISFDB links from editions (2026-11-13)

A book (Work) is linked to ISFDB *titles*; an edition is anchored to one
ISFDB *printing* (publication). The two must agree: **a book's ISFDB
titles are the titles its editions are printings of.**

Until 2026-11-13 they could disagree. Links were learnt from ISBNs — the
edition's ISBN found a printing, and the printing was asked its title —
and isfdb-adapter answered with the first book-length title in the
printing's contents. An omnibus printing contains the OMNIBUS title and
each novel in it, so it was often credited to a novel. The wrong link then
drove everything that trusts it: Peace and War was renamed The Forever War
(TitleCleanup), typed a novel (Isfdb::MainTitles), and merged into the
novel as a duplicate. Code had grown around the symptom — string-matching
"own printings", heuristics picking the right one of several links, a
pruning pass — instead of fixing the cause. Reviewed with Mark the same
day; the fix:

1. **isfdb-adapter**: a printing's title is the one of its own type
   (`pubs.pub_ctype`) — an omnibus printing is the omnibus's.
2. **Each printing keeps its own title** (`provider_editions.provider_work_id`),
   so a book's own printings are exact (`Work#own_isfdb_printings`, used
   by AuthorLinks and WorkSeriesSync), not judged by title.
3. **The cascade** (Isfdb::WorkLinks; Mark, 2026-11-15). Mark cleans the
   catalogue by setting each edition to its right ISFDB printing, and
   everything follows from that, at once:

   > edition's printing → the work's ISFDB title record(s) → the work's
   > type, first-publication year, language, title (by the main-title
   > rule) and series

   The work's ISFDB title records are *replaced* by the ones its editions'
   printings belong to — an anchored edition's printing's, an edition not
   yet anchored by its ISBN's printings (less any rejected for the work) —
   and the work's details are worked out again from them straight away.
   Nothing is copied from the edition into the work. A link Mark made
   himself stays; a work with nothing to go on (wanted, or found by title
   search with no ISBN) keeps the lookup's answer. It runs when a printing
   is changed (EditionChange → BookAddedJob), when a book is added, and
   nightly for every work (`rake isfdb:work_links` is the dry run).
   Replaced the first attempt — links added nightly, removed later by a
   reconciliation Mark approved as a list — which left works half-changed
   and their details stale, and took the decision away from the moment he
   had the context.
4. **Merging** refuses two books whose editions are printings of different
   title records (WorkMerge), whatever links they share.

5. **No "Wrong ISFDB link?" decisions** (Mark, 2026-11-15): he's setting
   every edition to its right publication, so a mismatch shows there;
   pending ones are closed nightly (TitleCleanup.close_questions), and a
   suspect-looking work title is left as it is rather than renamed.
   Still to go, once the cascade has run over everything: the rules for
   choosing among several title records on one work
   (Isfdb::MainTitles.ordered) and the suspect classification itself.

Words (Mark, 2026-11-15): **ISFDB title record** for ISFDB's record of a
book; **the work's title** and **the edition's title** for names. "Title"
alone is ambiguous here.

## Author, series and publisher pages (2026-11-08)

Linked from the book page: each author's name (`/authors/:id`), each
series (`/series/:id`), and each edition card's publisher (`/publisher?
name=`). An author page lists their books in publication order, other
roles (editor, translator) apart; a series page in series order,
numbered — so a gap shows (the Culture without *Use of Weapons*); a
publisher page the editions under that imprint, its spellings taken
together the way the edition picker groups them ("Panther" 48, "Panther /
Granada" 12, "Panther Books" 9). Each row carries the book's statuses
(`works/_book_list`, shared with the Books list).

**Publication series** — a publisher's branded line, numbered within it
(The Women's Press Science Fiction; the SF Master Series, ISFDB pub series
579) — are ISFDB's third kind, distinct from publisher and story series;
it's what Mark collects as a set and would want as a whole. isfdb-adapter
39814fc returns each printing's line and number and `GET /pubseries/{id}`
(deploy task ed9d4f02); line pages, and wanting a line, follow.

**Cover artist pages** (`/artist?name=`), since Mark collects for the
covers: a grid of his covers by the artist (owned or not, linked to the
book), their covers on books he wants (linked to bargain hunting), and
whether they're a favourite, and their covers on books he *has* but
isn't hunting — other printings, one tile per distinct scan, each with
**Want this cover**: the book onto the wishlist hunting just those
printings (`printing_override_ids`), an upgrade hunt. Both the artist
page and the bargain-hunting cover picker show the covers
`CollectingProfile#offered_printings` gives — the collecting rule's by
default, every physical printing (book clubs aside) behind a **Show all
formats** switch on each (Mark: the two displays should match). Choices
made in the all-formats view survive saving the rule's view. Keyed by name — cover artists are names on
editions, shared credits ("A, B") split. Linked from edition cards,
bargain-hunting cover cards and finds.

Data note, fixed 2026-11-08: the Goodreads import recorded cover artists
as co-authors (*Slan* — van Vogt, Chris Foss). `MisfiledArtistCleanup`
moved 103 such credits off books: 85 ISFDB credits with that book's
cover, 18 known cover artists who are never a lead author (Keith
Roberts, who also wrote, left alone); the name moved to the edition's
cover artist where that was empty; artists left with no books removed.

**ISFDB outranks an Open Library link** (2026-11-08, Continuum 4): an
edition's anchor is its ISFDB identifier, else the single ISFDB printing
its ISBN identifies — even when it's already on Open Library, since ISFDB
is the trusted source — else Open Library. Two ISFDB printings on one ISBN
leave an Open Library edition where it is. A book just added has its
printings looked up and its editions refreshed at once (BookAddedJob), not
overnight. isfdb-adapter@12e7172 counts ANTHOLOGY and NONFICTION titles as
books, so anthologies appear in search and get printing lists.

**Series from ISFDB** (2026-11-08, The Snow Queen Cycle): series came
only from the Goodreads import and Add a book set none — The Snow Queen
and World's End sat outside their cycle (538 of 2,376 books in a series).
Each ISFDB printing now keeps its title's story series and number
(`provider_editions.series_*`; isfdb-adapter@afa1388 adds the name).
`WorkSeriesSync` files a book in it: the series tied to that ISFDB series
(`series.isfdb_series_id`), else one of the same name (then tied), else a
new one, with ISFDB's number (0 = unnumbered). It adds memberships and
fills empty positions, never changes or removes either. Not matched by the
series a book's siblings are in — ISFDB's sub-series (Rincewind within
Discworld) would mis-tie a Goodreads series. Runs for a book just added
(BookAddedJob) or just wanted (WantPrintingsJob, since 2026-12-25), and nightly over the whole catalogue after the 02:40
printing refresh (Mark approved the dry run, 2026-11-09: 443 books, 96
into existing series, 347 into 242 new ones). A series also matches by a
near name — one holding the other word for word ("Confluence" / "The
Book of Confluence") with its books in that ISFDB series (books ISFDB
files in none don't count). The digest reports filings as a count and a
sample.

**ISFDB the only source of series** (2026-12-29, Mark). 202 series had come
from the Goodreads import and never been linked to ISFDB's, so *Shards of
Honor* was in both "Vorkosigan Saga" and "Cordelia Vorkosigan", and the
first, matching no one ISFDB series, listed only the three books Mark had
in it. The Goodreads code no longer makes series, and
`GoodreadsSeriesRetirement` (`bin/rails series:retire_goodreads`: the plan,
`APPLY=1` to do it) replaces the old ones: each goes and its books are filed
in ISFDB's, whose numbers also replace Goodreads' where those lingered. A
book ISFDB files nowhere ends up in no series (three, of 202 series: two crime
novels and *Earl Aubec*). There's no series of Mark's own, and no editing
one: that would need rules for when ISFDB adds or changes the same series,
for little gain. ISFDB files translations under their originals and novellas
under the text, not the book; isfdb-adapter (PR 25) gives both their series.
Lists (`docs/LISTS.md`) are not
series: a list is someone's opinion of a book. Another provider's series
would be kept on its printings (`provider_editions.series_*`), and used
only where ISFDB has none; there's no merging of names (*Mri Wars* is *The
Faded Sun*, and plenty that look alike aren't).

**Series in bigger ones** (2026-12-29). ISFDB files a book in one series,
but a series can be inside another: Cordelia, Miles and Quaddies in
Vorkosigan Universe. `SeriesParents` keeps `series.parent` (nightly, and
for a book just added or wanted; isfdb-adapter `POST /series/parents`),
adding the bigger one if it isn't here; no book is filed in it directly. The
book page shows both, search finds by either, and the bigger one's page
lists every book inside it (`/series/:id/volumes?nested=true`), each marked
with its own series. A book wanted from there is filed in its own.

**Cover proxy** (2026-11-12): ISFDB's image server trickles each cover
out at ~3 KB/s per connection (19–27s each), so the edition picker took
most of a minute. Every provider cover on a page now goes through
`/cover?u=` (CoversController, `cover_src` helper; known cover hosts
only): a cover in the cache (HasCoverImage, storage/cover_cache on the
volume web and worker share — the 2026-09-05 rebuild's cache, never
switched on for the running app until now) is served from disk with a
year's caching; a miss sends the browser to the provider as before while
CoverCacheFetchJob fetches it in the background. CoverCacheWarmJob (02:10 UK time)
saves every cover linked on another website, up to 1,000 a night, one at a
time with a pause, books Mark owns or wants first (all of them since
2026-12-29: opsimath should hold a complete copy, as those sites can shut us
out). A picture that's gone (404) is tried again after 90 days. The morning
digest job says in Discord when it hasn't run for 3 days.

**ISFDB covers come from its image backups** (2026-12-28), never from its
web server. ISFDB put Cloudflare's "are you human?" check in front of every
page on 2026-12-24, after a week of bot attacks, and covers opsimath hadn't
saved became broken pictures. ISFDB publishes its scans as 16 tar files on
Google Drive (images-0.tar to images-f.tar, ~18 GB), listed on its wiki's
ISFDB_Downloads page. `Isfdb::ImageBackups` keeps the tars whole in
storage/isfdb_images, each with an index, and reads a cover straight out of
one; the cover cache is looked in first. An ISFDB cover in neither is
**"Cover pending"**: ISFDB has one, and we're waiting for the next backup.
**"No cover"** means no source lists one.

IsfdbImageBackupJob (02:05 UK time) looks for new files: name, size and
date, without downloading. It follows the folders of images-*.tar linked from
ISFDB's blog (isfdb.blogspot.com/p/backups.html, as isfdb-adapter does for
the database; added 2026-12-28 at Mark's request), taking the last modified
where a part is there twice, else the file ids in config/isfdb_image_backups.yml. What's
new is brought in over a few nights, a file at a time. When it fails the job
fails; when no check has finished for 3 days, or ever, the morning digest job
says so in Discord.

The backups hold only the pictures ISFDB hosts. For about 40% of printings
with a cover it links to another site instead (nearly all Amazon), and those
are fetched from there. A site that refuses five in a row (401, 403, 429) is
left alone for a month, or a day for 429, then tried again with one; Discord
is told when that starts (`CoverSource`, 2026-12-29: Fantastic Fiction
refuses all 20 it has).

**A book's title is ISFDB's main title** (Mark, 2026-11-10): the title
of first publication, as a book added from ISFDB gets — library practice's
preferred title of the work; an edition printed under another title says
so on its card ("as Voyage to Venus"), and a replaced title stays as an
alternate title, which search covers and the book page lists with ISFDB's
variants ("Also titled …", 2026-12-25), so a match on one explains itself. Each linked book's main title and
variants come from isfdb-adapter `/titles/:id` (Isfdb::MainTitles,
nightly, monthly per book). TitleCleanup sorts differences into brackets,
cosmetic, variant (one of its variant titles), reworded (shares words)
and suspect (shares nothing — likely a wrong ISFDB link, never retitled).
Mark approved all but suspect as automatic (dry run: 52 brackets, 128
cosmetic, 58 variant, 71 reworded), applied nightly; the main title is
the English one (for a translation ISFDB's main title is the original's),
volume-number mismatches and no-letter ISFDB titles excluded. A suspect
book becomes a pending decision, "Wrong ISFDB link?" (`title_link_question`):
choose the right printing, take ISFDB's title, or keep Mark's — under
Pending decisions, not Settings (Mark: it's a decision about a book).
Earlier the same day, before main titles:

**Titles from ISFDB** (2026-11-10): a book's title is the book's, so
choosing an edition never changed it. For books linked to ISFDB, the
title follows ISFDB's (the one most of its printings carry) nightly when
the difference is only a bracketed Goodreads note or cosmetic (capitals,
punctuation, "&", a leading article) — Mark approved the dry run: 50 + 122
books (TitleCleanup). Anything worded differently (UK/US titles,
subtitles, or a book linked to the wrong ISFDB record — Kesrith → The
Faded Sun Trilogy) waits in Settings → Titles to review: take ISFDB's,
keep mine, or choose the right printing. The cog has a Title section
(sources' titles, or Mark's own); a title Mark sets is "manual" and never
changed or listed again.

**Wanting an edition in better condition** (2026-11-09): an owned
edition's panel on the book page has "Want this edition in better
condition" (BetterCopy): the book onto the wishlist hunting exactly that
printing (its ISFDB pub id in `printing_override_ids`); a book already
wanted keeps what it hunts and gains the printing. Needs the edition
linked to its ISFDB printing. Worded without "copy" — the interface talks
in editions.

**Scanning US mass-markets** (2026-11-08): many US mass-market
paperbacks carry a retail UPC instead of an ISBN barcode. The UPC names
only the publisher (digits 2–6) and cover price, shared by every book at
that price. The 5-digit add-on beside it is, by the publisher's
convention, ISBN-10 digits 5–9 (Tor: 0-8125-5010-2 → 55010) or the
ISBN's title part zero-padded (DAW: 0-88677-299-0 → 00299, found
2026-11-13 — publisher code lengths from the ISBN ranges,
`Isbn.publisher_prefix`); isfdb-adapter `/isbn/addon/:digits` tries both,
and UpcPrefix learns each UPC publisher's real ISBN prefixes — several for
some (Tor's UPC 037145 is 0812 and 0765) — seeded 2026-11-13 from
LibraryThing's UPC vendor → ISBN vendor table (wiki.librarything.com,
"ISBN" → "UPC to ISBN conversion", 40 entries), which also confirms digits
5–9 as the usual convention (it lists DAW as 0886).
Both scanners (web `barcode_scan_controller`, pocket `pocket.js`) read
through `app/assets/mobile/scan.js` — zxing-cpp in WebAssembly (zxing-wasm
3.1.6, served from our assets and cached for offline), because the
browser's BarcodeDetector can't read add-ons (nor exists in Safari). A
magazine's barcode (977, or a UPC whose add-on has two digits) goes to its
magazine instead: MAGAZINES.md, "Adding". A US paperback's
UPC + add-on is searched as "UPC add-on" (`UpcLookup`): isfdb-adapter's
`/isbn/middle/:digits` gives the printings with that middle, English and
physical ones kept; there's no published table of UPC publisher codes, so
`UpcPrefix` learns each one — a scan's candidate ISBN prefixes narrow the
publisher's until one is left (and the pocket snapshot carries the learnt
ones). Until then every candidate is offered. If the camera gets the UPC
but not its add-on in ~3s, the UPC goes in the search box for the five
digits to be typed. Offline, pocket matches the add-on against the
snapshot's own ISBNs.

**Author pages list their whole bibliography** (2026-11-08): an
author linked to ISFDB shows every English book-length title of theirs
in its own right (no retitlings or translations), grouped Novels /
Collections / Anthologies / Non-fiction / Omnibuses / Chapbooks, beside
the catalogue's books — "Want it" and "Add" for those Mark doesn't have.
The bibliography (isfdb-adapter `/authors/:id`, up to ~30s to build) is
kept on the Contributor (`isfdb_works`), fetched in the background when
the page is visited and missing or a week old. Authors were linked to
ISFDB only as a side effect of the living-author check, which looked up
wanted books' authors alone (247 of 1,224); it now covers every author,
wanted books' first, and visiting an unlinked author's page links them.
The artist page's ★ makes an artist a favourite or not, overriding the
owned-covers rule either way (the always / never lists).

**Authors linked through their books** (2026-11-08): each ISFDB
printing keeps its credited authors with their ISFDB ids
(`provider_editions.author_names/author_ids`; isfdb-adapter@d925a6b).
`AuthorLinks`, nightly after the printing refresh, links an unlinked
author when their books' own printings credit them by name with one id —
or, for a sole-author book credited under another name (a pseudonym, a
spelling), when two or more books agree. An author already linked by name
to a different id is reported (`AuthorLinks.plan`), not changed. A
linked author's life dates are then read by id; name search stays the
fallback.

**Removing a book** (2026-11-08, two Books of Blood): "Remove this book
from the catalogue…" at the foot of the book page (WorkRemoval) deletes
the work and its editions — for a duplicate or a mistake; getting rid of
a copy stays a status change. An edition another book shares only loses
its link. Readings and reviews move to another book by the same author,
or readings are deleted; a book with reviews must move them — a review is
never deleted with its book. Queued decisions close as moot.

**Series pages** (2026-11-08): a series tied to ISFDB (or whose books'
printings all name one ISFDB series) lists every book-length title ISFDB
files there (isfdb-adapter `/series/:id/volumes`, cached a day; other
languages' omnibuses left out) beside the catalogue's own members, in
series order. A book he doesn't have
gets **Want it** (into the catalogue, the series and the wishlist) and
**Add**. **Collect this series** is a `SeriesWant`, synced with the line
wants at 02:30: every book he doesn't own or want becomes a want for the
book (not a printing); "Not this one" sticks; stopping removes only its
wants. The publisher page lists the publisher's lines, a way into them.

Order (`SeriesOrder`, 2026-12-29): ISFDB's: its numbers in
a single series, and in one made of others those one after another, where it
numbers them (59% of them, some only partly). Where it numbers none
(Vorkosigan, Dune, Foundation) by publication, and the page says so.
ISFDB's numbers can't interleave the series inside one (*Gentleman Jole* is
Cordelia's, and comes after most of Miles's). Two translations of
one book are listed once.

Collecting fills the gaps in **the series itself** (Mark, 2026-12-30: Morgaine
had brought in an omnibus and a gamebook). That's the books ISFDB numbers,
whatever they are, since a series can be novellas (Murderbot) or anthologies;
where two share a number, the novel. A series without numbers is its novels.
The rest are under "Also filed here", each with its own Want it, and wants
collecting had already made for them go. The cost: a few real novels ISFDB
hasn't numbered (*Inhibitor Phase*) aren't collected by themselves.

**Publishers' lines** (built 2026-11-08): each stored ISFDB printing
keeps its line (`provider_editions.pub_series_id/_name/_num`); the book
page shows an edition's line ("The Women's Press Science Fiction #2"),
linking to `/lines/:id` — every number in the line (isfdb-adapter
`/pubseries`, cached a day), each marked Yours / Another edition /
Wanted / Missing, missing ones linking to Add a book. **Want it** (2026-12-31)
wants one number in the line's printing without collecting the line, whether
missing or held in another edition; it's Mark's own want, so "Stop
collecting" leaves it. **Collecting a
line** is a `LineWant` record, synced on creation and nightly at 02:30
(`LineWants::Sync`): every number that isn't Mark's printing — including
a book he has in another edition — and isn't excluded becomes a want
hunting that printing (`printing_override_ids`), a book not yet
catalogued being added from its ISFDB title. A want of Mark's own keeps
its covers and gains the printing; wants the line made remember it
(`wants.line_want_id`), so "Stop collecting" removes only those. "Not
this one" sticks (`excluded_pub_ids`). Sync waits for the full line —
never a partial list — so it starts after the mirror re-import that
brings line names.

The publication-series adapter deploy (39814fc) was reverted: the mirror
lacked the `pub_series` table (refresh.py's import allowlist); 6f7182f
adds it and lets the adapter cope until the re-import.

## #catalogue: what changed, on Discord (2026-11-07)

Mark: with nightly jobs now changing the catalogue on their own, a
summary of each change — in its own channel, out of #general's way.
Changes are recorded as they happen as `CatalogueEvent`s — one readable
line each ("Added The Days of Glory: Five Star (UK) 1973, owned", "Kraken
(Pan 2011): owned → sold", "Brasyl: 1 new printing in ISFDB") — rather
than read back from paper_trail, which stores only each record's previous
state. `origin` is "web" for Mark's edits, else the job.
`CatalogueReport` posts Mark's edits every 15 minutes once a burst has
settled, and a 04:30 digest of the jobs' changes: books newly found by a
provider, new printings of books already known (wanted books first,
starred), decisions the sweep closed, the phone app rebuilt. Recorded
where things change: add a book, want/unwant, printing changed, status
and purchase details, edition deleted, readings, review-screen and
metadata-cog decisions; KnownEditionsRefresh, the sweep, the snapshot
job. Posts go to the `DISCORD_WEBHOOK` incoming webhook, #opsimath (the
channel was #catalogue until 2026-11-25, when opsimath's other notifications
moved there too and it was renamed).

**New books by your authors** (2026-12-06) head the digest: NewReleasesJob
(04:20) asks the ISFDB mirror (isfdb-adapter `POST /releases`) for title
records dated in the last 30 days or forthcoming by any author in the
catalogue — whatever the book's status — or their pen names, and records
each new one once (a `new_release` CatalogueEvent: "[Title](ISFDB) by
Author — date · type"). Not news: omnibuses, "uncredited", other languages,
retitlings and translations of old books, chapbooks of old stories, books
by authors long dead, books already catalogued (NewReleases has the
rules). Those not out yet come from Google Books as well (`ForthcomingBooks`,
2026-12-31). It replaced an aswarm pipeline that scraped isfdb.org's
forthcoming-books page for every author into #general.

## Pending decisions stay live (2026-11-02)

Mark: anything that changes an edition outside the review screen can
leave decisions behind that no longer have anything to decide. Rather
than each feature cleaning up its own slice, `PendingDecisionSweep`
holds one rule: a decision about an edition closes when the edition is
gone (rejected), its source's record is gone (rejected), or every field
it disputes now agrees — publisher variants by the authority file, covers
by checksum (accepted, the same close a fresh fetch makes). It runs after
every interface change to an edition (review-screen accept, metadata cog,
"Not this printing?"), on any edition's destroy, and nightly at 3:10 over
the whole queue as a backstop. Measured on the prod copy the day it was
built: 0 of 418 moot (265 fully live, 52 agreeing on some fields), so it
prevents cruft rather than clearing a backlog.

## Settled (2026-11-02)

- **Reviews:** later. Posting to Goodreads was manual, so nothing is lost
  meanwhile.
- **Open Library covers:** cached locally, the same as ISFDB's.
- **Search:** submit-to-search, gentle on Open Library; must match
  editors and alternate titles, and fold punctuation.
- **The book page** becomes catalogue management (its job changes from
  reference, `docs/UI_PRINCIPLES.md` principle 2).
