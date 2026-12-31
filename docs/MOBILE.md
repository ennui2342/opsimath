# Mobile: the offline shop-lookup PWA

Status: **server side + PWA client built** (`Mobile::` services, the
snapshot generator, and the `/mobile` PWA — offline lookup, text search,
and `BarcodeDetector` scanning). Written early — before the client
existed — because the offline requirement constrains the *server* data
model, and those constraints are cheapest to honour while the model is
still being built (`PHILOSOPHY.md` principle 15's "deferred, not
foreclosed" applied concretely).

**Client divergences from this spec, as built:** the snapshot lives in
IndexedDB (not OPFS) and is queried with **sql.js** (not `wa-sqlite`);
app state (snapshot version, last-checked, API token) is in IndexedDB
too, not `localStorage`. Scanning is native `BarcodeDetector` only — no
`zxing-wasm` fallback yet (the button is hidden where it's unsupported).
Camera needs a secure context, so scanning works over
`opsimath.tail611131.ts.net` (HTTPS) but not the plain-HTTP
`opsimath.k8s.ecafe.org` ingress.

## The one use case

Standing in a bookshop, holding a book:

- **Do I already own an edition of this?** (yes / no)
- If not, **is it on my wishlist?** (yes / no)
- Show enough to disambiguate an edition: title, author(s), series, and
  for each edition I own — format, publisher, year, its identifiers — plus
  a small cover thumbnail.

That's the whole v1. No adding, no editing, no reading log, no storage
location ("Office shelf 3" is explicitly out of scope), no notes, no
reviews. **Read-only.**

It has to work with no signal — bookshop basements, rural high streets —
so every answer comes from data already on the phone.

A different question, **"what on this shelf is worth buying?"**, isn't
Pocket's: it needs the spines read from a photo, ISFDB, and judgement, and
the follow-ups ("these are 3 for 2") are a conversation. That's the `/shop`
skill (`.claude/skills/shop`), used by sending shelf photos to an opsimath
Claude session. Online only, on purpose (2026-12-31).

## Where this sits relative to Turbo Native

`PHILOSOPHY.md` principles 17/18 line up **Turbo Native** for an eventual
mobile client, and that still holds — but for a *different* client. Turbo
Native wraps the live Hotwire app in a native shell; every screen needs
connectivity. It was chosen over a PWA for *navigation feel* (the earlier
HTMX-in-a-PWA pain), never as an offline story — principle 15 says
outright "opsimath has no offline-capable client today."

This PWA is not a reversal of that. It's the right tool for a job Turbo
Native cannot do: **offline, read-only lookup**. If a rich *interactive*
mobile client is ever wanted (add a book from your phone, log a read),
Turbo Native is still the answer for that, and the two can coexist — this
PWA stays a focused single-purpose tool.

And because it's read-only, principle 15's multi-device offline-sync
machinery (librarium's `000018`–`000021`: last-write-wins timestamps,
tombstones, per-device cursors) stays deferred. There is no write path,
so there is nothing to reconcile. One-way snapshot, full stop.

## Architecture: a one-way snapshot

The data is tiny and changes slowly (~2,000 works / ~2,000 editions /
~300 wishlist items; the read-model subset is a few MB). So: the server
builds a **snapshot artifact**, the phone downloads it when it has wifi,
and all lookups run against the local copy. Not a live API per request,
not incremental sync — just "here is snapshot version N."

### The snapshot artifact

**Contents** — one flat list of *entries*, each a book you own or have
wishlisted, so the client runs **one** search / one barcode lookup, not
one per collection. A catalogued work and an unmatched wishlist item are
both an entry; a work's one-to-many editions hang off it and are joined
only after a hit, never searched. Built by `Mobile::ShopView`.

```
entries      id ("work:<id>" | "wishlist:<id>"), kind, title, subtitle,
             authors, series, series_position, year,
             owned, wishlisted, thumb,
             search_title, search_author, search_series,
             isbn10, isbn13, goodreads  -- entry-level: kind='wishlist' only (no isfdb —
                                        --   nothing's been matched yet)
editions     entry_id, format, format_detail, publisher, year,
             page_count, disposition, cover_artist, reading_status,
             isbn10, isbn13, isfdb, goodreads, thumb, sale, narrator, cover_pending
                                     -- kind='work' only; every edition of the work a Copy has
                                     -- passed through (owned + retired: replaced/sold/…); 1..n
                                     -- disposition: drives the ownership lozenge (owned first)
                                     -- reading_status: reading/read/dnf/tbr, same precedence as the
                                     --   web card's reading_badge (Mobile::ShopView#reading_status_of)
                                     -- isfdb/goodreads: the linkable ids for the shared edition-card footer
                                     -- sale: "On eBay £7.99" / "Sold £7.99" / "Spare …", the web card's
                                     --   words (SaleItem.edition_label); null when none (2026-12-15).
                                     --   A snapshot from before it has no column: read without it
                                     -- narrator: an audiobook's reader, "read by …" on the card's
                                     --   detail line (2026-12-20); older snapshots lack it, as with sale
isbn_index   isbn13, entry_id, edition_id   -- every ISBN form folded to 13
meta         version, generated_at
```

- `owned` = any `Copy` with `disposition: "owned"` for an edition of the
  work. `wishlisted` = a `WishlistItem` (matched to the work, or its own
  `kind='wishlist'` entry when unmatched — the only case today, see below).
- `editions` carries retired printings too (a `replaced`/`sold` copy),
  so a card can show *which* edition you hold now vs. used to. A work
  appears at all only if it's owned or wishlisted, so a purely-retired
  work never surfaces.
- `search_*` are normalised (lowercased) for the client's fuzzy match.
- `isbn_index` row shapes:
  - `edition_id` set → an edition you have a record of (owned **or**
    retired); a scan resolves to the work and marks that edition's card
    with its disposition.
  - `edition_id` null, `kind='wishlist'` → the wishlist item's own ISBN.
  - `edition_id` null, `kind='work'` → one of the **other printings**
    ISFDB knows for a work you own, that you have *no* edition record for
    (you have it in a different edition).
    An ISBN identifies an edition, not a printing, and publishers reuse
    it across printings *and* issue the same book with different ISBNs —
    so without this, scanning the paperback of a book you own in
    hardcover would read as "not in your collection." The build reads
    these from **`ProviderEdition`** (the per-work table of provider-known
    editions, `docs/CATALOG.md`; replaced the ISBN-only `WorkSiblingIsbns`
    cache 2026-11-02) — one query, no network.
    `KnownEditionsRefresh` (daily, ahead of the snapshot job; one pass per
    provider — ISFDB, and since 2026-11-03 Open Library) keeps it current;
    for ISFDB it fans `Isfdb::WorkEditions`
    (→ `/isbn/{isbn}/editions`) over catalogued works not yet refreshed,
    older than 7 days, or whose own ISBNs changed. It's off the build's
    critical path, so a slow adapter can't make the snapshot slow or
    non-deterministic — and a truncated refresh is logged, not silent.
- barcode / typed ISBN: `isbn_index` → `entries` row (+ the matched
  `editions` row, if `edition_id`); text: fuzzy over `entries.search_*` →
  then load `editions` on a hit.

**Format** — SQLite file (`snapshot.sqlite3`), thumbnails stored as
`BLOB` columns. One file, real indexed queries, thumbnails travel with
it. Read on the client via `wa-sqlite` over OPFS. (A one-hour spike on
`wa-sqlite` on a real Android phone comes first — if it's genuinely
unworkable the fallback is a gzipped-JSON payload held in memory, so the
generator keeps its serialisation behind one seam — but SQLite is the
decision, not a maybe.)

Note: nothing sets `WishlistItem#work_id` today — the Goodreads flow
deletes a wishlist item on acquisition rather than linking it — so in
practice every wishlist entry is `kind='wishlist'` and no work entry
comes back `wishlisted`. `ShopView` handles the matched case anyway
(costs nothing) in case that flow ever changes.

**Thumbnails** — a single declared Active Storage variant, ~120×180,
WebP, pre-generated (eager `process`, plus a one-off backfill) so
building the snapshot is a copy, never on-demand image processing:

- Owned editions: `Edition#cover_thumb` — the `:thumb` variant, or `:front`
  (the right-hand side) when the cover is the whole jacket opened flat.
- Wishlist entries: these carry only a bare `cover_url` string today, not
  an attachment. They get a thumbnail too — so `WishlistItem` needs a
  real `cover_image` attachment: download `cover_url` into Active Storage
  when the entry is created (or a backfill job over existing ones), then
  the same `:thumb` variant applies. See constraint 6.

**Size budget: < 25 MB.** Current scale lands around 15 MB. Revisit the
format if the collection multiplies.

**Versioning + endpoint** — served from a stable path behind an
`ApiToken` (the existing single-user token mechanism, `PHILOSOPHY.md`
principle 19), with a version/ETag so the client only re-downloads when
it actually changed:

- `GET /mobile/snapshot/version` → `{ version, generated_at, bytes }`
- `GET /mobile/snapshot` → the file (supports conditional GET)

**Generation** — a background job produces the artifact and bumps the
version. Cadence: on every deploy, plus a nightly rebuild (the data
changes via the hourly Goodreads sync). Cheap — it's a single query and a
few MB.

## Refresh behaviour

**Automatic, on wifi.** When the PWA is open (or via a Background Sync /
Periodic Background Sync registration where supported) and the device is
on an unmetered connection, it polls `/mobile/snapshot/version`; if the
server version is newer, it downloads the new snapshot in the background
and swaps it in atomically.

**Plus a manual check.** v1 also shows a "last updated 3 days ago" line
with a "check now" button — for the case where you know you added
something at the desk this morning and want it before walking into the
shop. Same download path; ignores the metered-connection gate since the
user asked for it explicitly.

Metered-connection downloads are skipped (a 15 MB pull shouldn't land on
mobile data unprompted). `navigator.connection` gates this where
available; where it isn't, default to "only when the SW says we're
online and the user opened the app," and lean on the fact that a stale
snapshot is still fully functional.

## The client (PWA)

- **Install**: standard web app manifest + `beforeinstallprompt`, "add to
  home screen". Served by the Rails app (the `app/views/pwa/` scaffold is
  already there, currently unwired — routes commented in `config/routes.rb`).
- **Local store**: the snapshot SQLite in OPFS via `wa-sqlite`; a small
  bit of app state (current snapshot version, last-checked time) in
  `localStorage`.
- **Offline shell**: a Service Worker precaches the app shell (HTML/CSS/JS
  for the lookup screen) so the PWA opens with no network. This is *only*
  the lookup UI — not the full opsimath web app.
- **Lookup flow**:
  1. **Barcode** — `BarcodeDetector` (native in Android Chrome) over a
     `getUserMedia({ facingMode: "environment" })` camera stream, polled
     ~4×/s; the EAN-13 is an ISBN-13, matched exactly against
     `isbn_index` (which folds every edition/wishlist ISBN to isbn13).
     The scan button is hidden where `BarcodeDetector` is unavailable —
     a `zxing-wasm` fallback is a possible follow-up. Older US mass
     markets carry a **publisher retail UPC-A** (`0 37145 …` is Tom
     Doherty / Tor, for example) instead of a Bookland EAN. It's the same
     everywhere that printing is sold, but it doesn't map to an ISBN and
     opsimath holds no UPC data, so a detected 12-digit UPC just prompts
     "type the ISBN from the cover". (ISFDB has a UPC identifier type but
     coverage is thin — a real-yield probe before any integration.)
  2. **Text / ISBN** — type title / author (fuzzy match against the
     normalised search keys), *or* type an ISBN-10/13 (dashes and spaces
     fine): a query that's all digits/`X`/dashes is converted to ISBN-13
     and run through the same `isbn_index` lookup as a scan. This is the
     fallback for damaged or UPC-only barcodes.
- **Result**: one of three states, unambiguous and glanceable —
  - **Owned** — a work header (title / series / author · year) followed by
    one **edition card per printing a copy has passed through**, each in
    the shared edition layout (`docs/DESIGN_SYSTEM.md` "Edition card",
    reorg brought in step 2026-09-04): cover thumbnail, bold headline
    (`publisher · year · pages`, falling back to format when that's all
    there is), a lozenge row (**OWNED / REPLACED / …** then **READ /
    READING / DNF / TBR**), a muted detail line (format · cover artist),
    and the two-row identifier footer with ISFDB / Goodreads hyperlinked.
    A scan/ISBN that resolved via a sibling ISBN (you own a *different*
    printing) still reads Owned, with a "you own a different edition"
    line above the title; the matched card is marked. `pocket.js`'s
    `editionCardHtml` / `idFooter` are the JS twin of
    `Ui::EditionCardComponent`.
  - **On wishlist** — amber; a work header (title / series / author, no
    year — a wishlist item carries no publish date at all) followed by
    one card in the same shape an edition card uses (`pocket.js`'s
    `wishlistCardHtml`, 2026-09-04): same size, left-aligned cover, and
    since there's no publisher/year/pages to headline with, the WISHLIST
    lozenge simply sits where the headline line would be (flush top-left,
    same as an edition card's own pills row), with the
    isbn10/isbn13/goodreads identifier footer underneath (a wishlist
    item carries no isfdb id — it hasn't been matched to anything yet).
    A work you already own one printing of but still wishlist another edition of
    keeps the compact inline lozenge next to its title instead — it
    already has real edition cards below.
  - **Neither** — grey; "not in the collection or wishlist".

The scan UX is the make-or-break — see "To validate" below.

## Constraints on ongoing server development

These are the reason this doc exists now. Honour them as the data model
and features are built:

1. **Identifier completeness.** Every edition that *could* have an ISBN
   ends up with both `isbn10` and `isbn13` in `EditionIdentifier`,
   normalised and check-digit valid. Barcode scans give EAN-13 — don't
   make the client derive it. Pre-ISBN books stay title/author-only, and
   that's fine; the rule is that the enrichment pipeline must never drop
   an ISBN it had access to.
2. **A declared `:thumb` variant** (~120×180 WebP), generated eagerly for
   every edition *and every wishlist entry* with a cover, so the snapshot
   export never does image work. Its bytes are also cached in
   `mobile_thumbs` (keyed by variant blob key, filled by
   `rake mobile:warm_thumbs`) so the build reads all ~1.4k thumbs in one
   query instead of a blob download each — the download scales with the
   whole library and re-fetches bytes that almost never changed. Pure
   derived cache: safe to truncate.
3. **One "shop view" read model.** "Do I own an edition of this work" and
   "is this work wishlisted" must each be answerable in a single query,
   and serialisable. Resist spreading that logic across
   controllers/helpers in ways a batch export can't reproduce (same
   spirit as `Reading` count being a derived query, not a stored field).
   This read model doubles as the shape of any future public API.
4. **The snapshot generator is first-class**, tested, and rebuilt on
   deploy. If a schema change breaks it, that's a failing build, not a
   surprise.
5. **Zero server round-trips in the lookup path.** The app may grow
   online features later, but the shop use case must be answerable purely
   from the local snapshot. Anything it needs must be a plain,
   denormalisable column/association — never a runtime computation that
   needs the app running.
6. **Wishlist parity with editions for lookup.** Capture a
   `WishlistItem`'s ISBN when it's known (so a scan matches a not-yet-owned
   book), and give `WishlistItem` a real `cover_image` Active Storage
   attachment — download `cover_url` into it on create, backfill the
   existing ~300 — so wishlist entries carry a `:thumb` the same way
   editions do. This means `DATA_MODEL.md`'s deferred "downloading/storing
   an image is deferred until the book is actually acquired" note gets
   revised: the wishlist thumbnail is now in scope.

   Backfill sources (`Mobile::WishlistCoverBackfill`): the Goodreads RSS
   feed image (a CDN URL, but only the ~100 most-recent items), then the
   **ISFDB mirror's `cover_url` for the item's ISBN**. Scraping
   `www.goodreads.com` book pages for `og:image` is *not* an option —
   the site is behind AWS WAF and 202-challenges scripted requests (the
   CDN URLs it serves are fine, we just can't read the page to get
   them). Items with no ISBN and outside the feed window stay
   cover-less; a wishlist hit shows fine without a thumbnail.

## Non-goals (v1) / deferred

- Any write path (adding, editing, logging a read). If it ever happens,
  `PHILOSOPHY.md` principle 15 + librarium's sync migrations are the
  reference — not before.
- iOS. The target is Android; iOS PWA support is weaker and not a
  priority.
- Storage location, condition, acquisition data, notes, reviews, reading
  history.
- Full-size covers — thumbnails only.
- App-store distribution — it's an installed PWA.
- Persisting sibling editions as opsimath domain data. Assessed 2026-09-02:
  the only concrete need is the mobile ISBN index, satisfied at snapshot
  build time; a future web-app "switch edition" picker (for when
  enrichment matched the wrong printing) is inherently a *live* query and
  would call `Isfdb::WorkEditions` the same way. opsimath treats ISFDB as
  a live source, not a mirror to sync. Revisit only if the importer turns
  out to be creating duplicate `Work`s that a broad ISBN→work index would
  prevent — measure first.

## Settled

- Client: PWA first; Turbo Native still lined up for a later interactive
  client.
- Snapshot: SQLite, one file, thumbnails as BLOBs.
- Refresh: automatic on wifi **and** a manual "check now" button.
- Scope: owned / wishlist / neither. No location, condition, notes, etc.
- Wishlist entries get a real `cover_image` attachment and a `:thumb`.

## To validate before building further

- **`wa-sqlite` + OPFS on a real Android phone** — reading the snapshot,
  running the ISBN + fuzzy-text queries. If unworkable, fall back to a
  gzipped-JSON payload (the generator keeps serialisation behind one
  seam).
- **`BarcodeDetector` on the same phone** — the scan-in-a-shop UX is the
  make-or-break; confirm it before committing to the PWA over native.


## Prices (2026-11-03)

Mark: "since we now have price data for the wishlist per edition, surface
it in the offline app so I can see if a particular edition is a good
price". The snapshot carries, for each wanted book (`wants`): its target
and collecting rule, and each cover the rule offers (`covers`) with its
eBay going rate — median, listing count and cheapest over the cover's
live listings, dismissed ones included (as `/finds` judges them) — plus
every ISBN its printings carry (`cover_isbns`). A wanted book is now
scannable by every printing its work's known editions carry, not just
the ISBN it was wanted under.

On a scan, the printing's cover comes first ("This printing on eBay —
usually £11.02 · 23 listings · cheapest £3.52"); a reused ISBN shows every
cover it was printed under ("check which you have"). Then the other
covers being hunted, with uncovered ones folded into one "No listings
right now" line. Under 3 listings there's no "usual", just the prices.
Buy-new books say so instead. Snapshots built before this simply lack the
tables and the block doesn't show.

## Magazines (2026-12-29)

"Do I have Interzone #94?" The snapshot carries every issue of Mark's
magazines, gaps too (`magazines`, `magazine_issues`: name, number, date,
status, ISBNs; an issue on file points to its entry for the card). Issues that
were never on paper are left out, and a gap has no picture. The seven magazines tried
(about 3,400 printings) take 370 KB.

- "interzone" gives the run in ranges of numbers: owned, wanted, missing.
  Analog goes by volume, so it's told by year.
- "interzone 94" or "analog april 1975" gives the issue, "analog 1975" a list.
  Issues aren't listed among the books. The rules are `Periodicals::Search`'s,
  written again in `pocket.js`: change both.
- A magazine's barcode, scanned or typed, opens it with a box for the number.
  One not known yet is asked about once and kept on that phone (IndexedDB);
  said in Add a book instead, it reaches the snapshot for good.
- A snapshot from before the tables existed simply has no magazines.

`test/system/pocket_magazines_test.rb` runs all this in a browser on a real
snapshot.

## Scanning (2026-11-08)

The scanner reads through `scan.js` (zxing-cpp in WebAssembly, shared with
the web app's scanner), not BarcodeDetector — so it works in Safari too,
and reads a US mass-market's UPC add-on. `zxing_reader.js` / `.wasm` and
`scan.js` are in the service worker's shell cache. A UPC + add-on (scanned,
or typed "UPC add-on") matches the snapshot's ISBNs by their middle digits,
narrowed by the learnt `upc_prefixes` table (docs/CATALOG.md, "Scanning US
mass-markets").
