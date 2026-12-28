# Magazines

**Status: agreed with Mark 2026-12-28. Built, all seven steps: the records,
their nightly sync, the magazine's page, statistics, search, collecting,
scanning (with the gaps in the pocket app) and eBay.** Mark has a run of
Interzone to add, and some Analogs.
He wants to see the gaps in a run and put them on the wanted list, as he can
with a book series.

## The shape

Library practice, which this follows: a magazine is catalogued once, as a
*serial*, and its issues are recorded beneath it by number and date (MARC 21
holdings: "enumeration and chronology").

| Level | Record | Example |
|---|---|---|
| Magazine | `Periodical` (new) | Interzone, ISSN 0264-3596 |
| Issue | `PeriodicalIssue` (new) → `Work`, form `periodical` | #94, April 1995 |
| Printing | `Edition` | the A4 print copy; the ebook of the same issue |
| Mark's copy | `Copy` (internal, as for books) | owned, sold, replaced |

An issue is its own Work, so reading, reviewing, rating, wanting, selling and
the pocket app work on it as they do on a book.

### Not a Series

A story series and a magazine look alike (a name, numbered members, gaps) but:

- a magazine has an ISSN, dates as well as numbers, volumes, special issues
  and changes of title;
- "Series to finish", series wants and recommendations would treat 300 issues
  as unread books;
- series membership comes from ISFDB's title records, and for magazines those
  are the wrong unit (next section).

**Years are not sub-series.** An issue has a date; the page groups by year.
**Publisher is not the link either**: it belongs to the edition. ISFDB has
Interzone under David Pringle, TTA Press, then MYY Press.

### What ISFDB has

Looked up in the mirror, 2026-12-28. The whole of ISFDB is already imported,
magazines included (88,636 issues); only isfdb-adapter leaves them out.
**No extra storage is needed.**

| ISFDB series | Records | Ebooks | With a cover | With a number in the note |
|---|---|---|---|---|
| Interzone (25495) | 306 | 13 | 306 | 306 |
| Shoreline of Infinity (40411) | 70 | 34 | 70 | 68 |
| Astounding Stories (20465) | 82 | 0 | 82 | 82 |
| Astounding / Analog 1937–1971 (15031) | 411 | 0 | 411 | 411 |
| Analog (9094) | 582 | 3 | 581 | 578 |
| Astounding/Analog, UK (28873) | 222 | 0 | 222 | 207 |
| Clarkesworld Magazine (26273) | 216 | 146 | 191 | 184 |
| Clarkesworld, print issues (35233) | 109 | 0 | 109 | 104 |

- **An ISFDB publication is one printing of one issue.** That's the unit to
  link to. Shoreline of Infinity, Summer 2015 has three: two print, one ebook.
- **Its title record is a year of an editor's work** ("Interzone - 1985",
  type EDITOR), shared by several issues. An issue must therefore never take
  its links, title, year or type from its title record, as books do.
- **Issue numbers are only in the notes, as free text**: "#94 …", "<li>#8",
  "Volume 29, Number 5". Reading them is a parser with a report of what it
  couldn't read, not a guess. The "with a number" column is a rough search,
  so it's an upper limit on what will parse.
- **The issue's name is a date**: "Interzone, April 1995", "Summer 2015".
- **One magazine can be several ISFDB series** (Astounding to Analog).
- **Some issues are only reached through a variant title record**: a year
  credited to a variant of the editor's name names no series, only its main
  title does (82 Astoundings, 11 Interzones). isfdb-adapter follows it.

## Data model

**`Periodical`**: `name` ("Astounding / Analog"), `issns` (a list: Analog has
had at least two), `isfdb_series_ids` (a list), `related_periodical_id`
(a UK edition → the original), `synced_at`.

**`PeriodicalIssue`**: every issue ISFDB knows, on file or not. This is what
makes gaps a query, not a comparison done while the page loads.

| Field | Notes |
|---|---|
| `periodical_id`, `work_id` | `work_id` is empty until the issue is owned or wanted |
| `number`, `volume`, `volume_number` | text: "282", "250-251"; empty when ISFDB gives none. Analog has only the last two |
| `label` | the date as printed: "Summer 2015", "July-August 2019" |
| `title` | the magazine's title on that issue ("Astounding Science-Fiction") |
| `date` | EDTF, for order and year |
| `printings` | its ISFDB publications (id, date, binding, cover…), found by id with `with_publication` |
| `paper` | whether it was ever on paper: if not, it's no gap |
| `wish` | "wanted", "not_wanted" (not interested) or nothing |
| `field_sources` | a number Mark corrects stays corrected |

Printings are gathered into an issue by the date as printed ("Summer 2025"),
and by number, but not when more than six months apart (`Periodicals::Issues`).
The paper copy's number and date win over an ebook's. On the mirror's records
(2026-12-28) that gives Interzone 303 issues, 293 of them on paper, each with a
number and none missing from 1 to 305. `bin/rails magazines:report` lists what
needs a look: Shoreline's paper Summer 2024 and Summer 2025 both say 38, for
one. The page will let Mark correct a number, join or split.

The nightly `PeriodicalSyncJob` (02:20) keeps the issues up to date
(`Periodicals::Sync`). A magazine that fails fails the job, and the morning
digest says so when one hasn't been brought up to date for three days.

A Work's title is built from its issue: "Interzone #94 (April 1995)".

**One magazine across title changes.** Astounding Stories, Astounding Science
Fiction and Analog are one Periodical, each issue keeping its printed title.
The British reprint edition is its own Periodical, related to it.

## The magazine's page

`/magazines/interzone`, and `/magazines` for all of them.

- Covers by year, in issue order. Owned in colour; wanted marked; a **gap**
  faded with its number and date. ISFDB's covers are already held
  (CATALOG.md), so a 300-issue page needs no outside requests.
- Progress at the top: "you own 143 of 292 · 12 wanted · 137 missing"
  (made-up figures).
- Filters: **All / Missing / Owned**, and a from–to range.
- **Tick several, then "I own these", "Want these" or "Not interested"**
  ("Neither" clears a wish; "I don't own these" undoes a mistake, but not for
  an issue read, reviewed or sold). Shift ticks a run; on a phone, set a range
  and tick all shown. It takes the paper printing; where there are two, a menu
  under the cover says which.
- **Details** shows an issue's printings and corrects its number or date, which
  the nightly sync then keeps.
- Numbers in the run that ISFDB has no record of are listed above the covers, so
  a hole in ISFDB isn't mistaken for a full run.

The parts are the standard ones (DESIGN_SYSTEM.md): `Ui::EditionCardComponent`
`:tile` for issues on file, `Ui::BookCandidateCardComponent` for the rest.

## Collecting: gaps onto the wanted list

As a series or a list is collected (SeriesWant, BookListWant), a
**`PeriodicalWant`** is the wish for the run:

- **Scope**: the whole run, or the range shown on the magazine's page, by
  number or year ("#1 to #193", "from #194"). Paper only.
- `Periodicals::Collect` wants every missing issue in scope (its `wish`),
  nightly after the sync, so a new issue joins by itself if the range is
  open-ended. The issue points back to the PeriodicalWant.
- "Not interested" leaves an issue out for good. Stopping, or narrowing the
  range, removes the wishes it made and leaves Mark's own.
- Single gaps can be wanted without collecting the run.
- **The wish is on the issue, not a `Want`** (2026-12-28, changed from the first
  design): a gap needs no Work, and the wishlist and eBay sweep, which go by
  Wants, aren't given a hundred each.
- **On the wishlist a magazine is one row** ("Interzone: 137 issues wanted"),
  opening its page: 137 rows would bury the books.

### Bargain hunting

Built 2026-12-29. The book rules (BARGAIN_HUNTING.md) don't fit, so magazines
have their own, run by the same nightly `EbaySweepJob`:

- **One search per magazine, not per issue** (`Ebay::PeriodicalSweep`), for
  each with an issue wanted: "interzone", UK sellers, eBay's Books, Comics &
  Magazines, cheapest first, up to 1,000. The narrower Magazines category
  would miss a quarter: sellers file Interzones under Books. "Analog" and
  "Astounding" are searched with "(science,fiction,magazine,stories)", any of
  them. A night's search is about 10 to 40 calls a magazine.
- **The title says which issue** (`Periodicals::ListingReader`), by number,
  date, or volume and number. The number and date check each other; over a
  year apart, it isn't read. On 2,300 real listings (2026-12-28) it read
  about 1,100 single issues and 90 lots, checked by eye in samples, and left out the Burroughs novel, the
  anthologies and the comics. The photo isn't compared with the cover, as it is
  for books: it's shown beside it.
- **British printings of a US magazine are left out**, by the word, or by a volume
  too low for the date: December 1955 is Vol. LVI in America, XI in Britain.
- **"Choose your issue" listings are opened**, and each issue in stock is
  recorded as a listing of its own. One had 166 Interzones.
- **Lots are wanted here.** The issues come from the title ("X5 #165 to 167,
  172 & 173", "Complete 1966 Run (12 Issues)"), else the description, and have
  to come to the number of copies stated. Else it's shown as "doesn't say
  which issues", and never announced.
- **A bargain** (`Periodicals::Offers`) is at or under the price Mark sets for an
  issue of that magazine, delivered. With none set, it's 60% or less of what
  issues within three years of its date go for, given five to go by. A lot is
  judged by its price for each issue in it he wants.
- **Always hunted**, living authors or not, and no format rule.
- `/magazines/interzone/ebay` has the bargains, everything he wants that's for sale, and
  the same **by seller**, whoever has most first, to post together. Finds has a
  line for each magazine with bargains, as does the morning's Discord message.
- A magazine eBay wouldn't answer for fails the job, after the rest is done.

## Adding

1. **From the magazine's page**, by ticking covers. The main way, for a run.
2. **Add a book, or the header search**, "Interzone 94" or "Analog April 1975"
   (`Periodicals::Search`): his magazines and their issues appear above the
   books, and a gap is owned or wanted from there. Every word has to be the
   magazine's name, a number or a date, so "Analog 3" (a Panther anthology)
   isn't an issue. A magazine he hasn't added isn't looked for among the
   books: Add a book links to the search of ISFDB's magazines.
3. **Scanning finds the magazine; Mark enters the issue number.** A magazine's
   barcode is its ISSN with 977 in front, the same on every issue. A scan
   opens that magazine with the number box ready; typing 257 shows that
   issue's cover, whether it's owned, and "I own this" / "Want this". An issue
   without a number is picked by its date.

   The small extra number beside the barcode is ignored. On Mark's Interzones
   #245 (March-April 2013) and #257 (March-April 2015) both have 02, #244 has
   01 and #267 has 67: the second issue of any year, then later the end of the
   issue number. Other magazines differ again. Early issues have no barcode.
   `Periodicals::Barcode` keeps the part every issue shares: 977 and seven
   digits of the ISSN (the last digits change with the price), or a US issue's
   whole UPC. The ISSN is read from ISFDB's notes by the sync, where three or
   more give it. One that isn't known, a US UPC above all, is asked about
   once ("Which magazine is it?") and kept in `periodicals.barcodes`. A bare UPC
   may be a US paperback's too, so that advice stays beside the question; the
   small barcode tells them apart, two digits for a magazine and five for a book.
4. **Some magazines have ISBNs** (Shoreline of Infinity, Clarkesworld in
   print). Typed or scanned, one is found among his magazines' issues; one of
   a magazine he hasn't is said to be a magazine's, never offered as a book.

## Reading and statistics

- Magazines are kept out of the book counts: the yearly goal, pace, "books
  owned", author and series figures. They get their own line on the home page
  ("Also 12 magazine issues read"). (Mark, 2026-12-28.)
- This lowers past years by the issues already counted as books. At least two
  have readings (Interzone #282, Clarkesworld 238).
- An issue's authors aren't its Work's authors: a hundred issues would
  otherwise appear on the editor's author page.
- **Not now:** an issue's contents. ISFDB lists every story, so "which issue
  has this story?" and "first published in Interzone #45" are possible later.
  Nothing here gets in the way of it.

## What must leave issues alone

Each needs a test with an issue in it:

- `Isfdb::WorkLinks#cascade` and `LinkReconcile`: no title record link.
- `Isfdb::MainTitles`, `TitleCleanup`: would rename to "Interzone - 1985".
- Series sync, "Series to finish", recommendations, author bibliographies.
- `KnownEditionsRefresh`: an issue's printings come from its Periodical.
- The Open Library matcher, which has already linked issues to its own works.

## isfdb-adapter

All read-only, on tables it already has. Books' endpoints don't change.

| Endpoint | Gives |
|---|---|
| `GET /magazines/search?q=` | magazines by name: series id, years, issue count, parent series |
| `GET /magazines/:series_id/issues` | every publication: id, title, date, format, publisher, price, cover, cover artist, note |
| `GET /isbn/:isbn` | for a magazine, says so and gives its series, null for a book |

The adapter hands over the note; opsimath reads the number out of it, where a
correction can be kept.

## The eight that were books

Shoreline of Infinity 17, 19, 29 and 31, Clarkesworld 129, 137 and 238, and
Interzone #282 were in the catalogue as books. They're converted once, by a
script that isn't part of the app (Mark, 2026-12-28): a magazine is added as
one from now on, so nothing here turns a book into an issue. Interzone #282 is
the paper copy; the Goodreads import had it as an ebook.

## Build steps

Each is usable by itself.

1. **isfdb-adapter** endpoints (its own repo: a PR and a task for its deploy).
2. **Magazines and issues**: the two tables, the sync, the number parser with
   its report, and the guards above. Interzone, Shoreline and Analog as tests.
3. **The page**: covers, gaps, ticking to own or want.
   *Mark can add his Interzones here.*
4. **Statistics** apart from books; search and Add a book.
5. **Collecting** a run, and one row on the wishlist.
6. **Scanning** to the magazine, then the number; the pocket app shows gaps
   offline ("do I have #94?" in a shop): MOBILE.md, "Magazines".
7. **eBay**: one search a magazine, menus and lots.

The nightly sync joins the 02:00–05:00 window, with a test that runs it and a
place in the digest's overdue check, as for ISFDB's image backups.

## Settled with Mark (2026-12-28)

1. **An ebook doesn't fill a gap.** The run is print, and an ebook owned shows
   as such. Clarkesworld is mostly online, so its print issues are the run.
2. **Special issues count towards the run**, numbered or not (Shoreline's
   festival editions): a missing one is a gap. Variants of one issue (another
   cover, a second printing) don't: they're printings, and owning any print
   one fills the gap.
3. **A barcode identifies the magazine only**; the issue number is typed (see
   Adding).
