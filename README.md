# opsimath

A personal system for cataloging a physical book collection (mostly SF
paperbacks, often pre-ISBN), tracking reading — including rereads — and
managing short reviews published as **scifipraxis** across Instagram,
Goodreads, and a personal website.

Spiritual fork of [librarium](https://github.com/FireBall1725/librarium),
rebuilt from first principles in Ruby for a single collector rather than
a shared/multi-tenant system. See `docs/PHILOSOPHY.md` for what's carried
over, what's deliberately dropped, and why.

## Status

In daily use, deployed on the k8s homelab cluster, with about 2,500 works
catalogued. opsimath is the catalogue of record. The collection came in
from Goodreads (a CSV import, then an RSS sync until Goodreads removed its
RSS feeds in October 2026), and books are now added directly. What's built:

- **Catalogue** — works, editions and (internally) copies. Books are
  added by title, author or ISBN (typed or scanned, including US UPCs),
  choosing the edition by cover from ISFDB and Open Library. Each edition
  is set to its ISFDB publication, and its work's details follow from
  that (`docs/CATALOG.md`).
- **Reading** — readings and rereads, a reading-pace home page with a
  yearly goal, and reviews stored as Markdown.
- **Wanting and buying** — a wishlist, collecting by reading list (award
  winners and shortlists, curated lists — `docs/LISTS.md`) or by
  publisher's line, and nightly eBay bargain hunting (`docs/BARGAIN_HUNTING.md`).
- **Housekeeping** — authority control for publishers and the like
  (`docs/AUTHORITY_CONTROL.md`), a review queue for decisions, and a
  Discord digest of each night's catalogue changes.
- **Pocket** — an offline phone app for checking the collection in a
  bookshop, with barcode scanning (`docs/MOBILE.md`).

## Running it locally

```sh
docker compose up -d
```

Web at `http://localhost:3000` (redirects to login — no user exists yet;
create one via `docker compose run --rm web bin/rails runner
"User.create!(email_address: '...', password: '...')"`). `db:prepare`
runs automatically on boot. See `docker-compose.yml`'s comments for the
Postgres 18 volume-path and Solid Queue multi-connection gotchas already
hit and fixed once.

### UAT before pushing

`bin/uat` brings up a second stack (`docker-compose.uat.yml`, port 3001)
that runs the real production image as `RAILS_ENV=staging`, and
`bin/uat-db-pull` mirrors the live production database and cover images
into it. Use it for a hands-on pass on a change before pushing to
`master` (which deploys straight to production). Full workflow:
[`docs/STAGING.md`](docs/STAGING.md).

## Docs

- [`docs/PHILOSOPHY.md`](docs/PHILOSOPHY.md) — why this project exists, the
  guiding principles, what it's explicitly not trying to be.
- [`docs/DATA_MODEL.md`](docs/DATA_MODEL.md) — the entity model: Work,
  Edition, Copy, Reading, Review, and how they relate.
- [`docs/CATALOG.md`](docs/CATALOG.md) — the catalogue: adding books,
  editions and their ISFDB/Open Library links, titles, the nightly jobs.
- [`docs/HOME.md`](docs/HOME.md), [`docs/LISTS.md`](docs/LISTS.md),
  [`docs/BARGAIN_HUNTING.md`](docs/BARGAIN_HUNTING.md),
  [`docs/AUTHORITY_CONTROL.md`](docs/AUTHORITY_CONTROL.md) — the reading
  home page, reading lists, eBay bargain hunting, authority control.
- [`docs/SELLING.md`](docs/SELLING.md) — selling duplicates and replaced
  copies on eBay: photograph, check, approve.
- [`docs/MAGAZINES.md`](docs/MAGAZINES.md) — magazines, their issues and
  gaps (design, not built)
- [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) — the Goodreads import
  and sync, as built (historical: Goodreads' RSS is gone).
- [`docs/MOBILE.md`](docs/MOBILE.md) — the offline shop-lookup PWA
  ("pocket").
- [`docs/STAGING.md`](docs/STAGING.md) — the UAT stack.
- [`docs/UI_PRINCIPLES.md`](docs/UI_PRINCIPLES.md) — why the frontend is
  shaped the way it is; the reasoning a new screen gets checked against.
- [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md) — the concrete tokens,
  components, and screen skeletons that reasoning has produced; the
  checklist a new screen runs against.

## Stack

Ruby 4.0 / Rails 8.1 — chosen over the project's original Python starting
point; see `docs/PHILOSOPHY.md` principle 17 for why. Postgres. Hotwire
(Turbo + Stimulus) and Tailwind (v4, via `importmap-rails`/
`tailwindcss-rails` — no Node toolchain) for the web UI. Mobile: an
offline read-only shop-lookup PWA (`docs/MOBILE.md`); Turbo Native
stays in view for a later interactive client. Solid Queue
for scheduling and background jobs, PaperTrail for versioning, Rails 8's built-in
authentication generator for a single-owner login gate — see principles
13, 15, 18, and 19. Minitest + fixtures + Capybara system tests (Rails
defaults) for testing. Docker for local development, to keep the host OS
clean. Deployed on the k8s homelab cluster: pushing to `master` runs CI,
which builds a versioned image only if it passes, and Flux rolls it out
(manifests in `~/projects/k8s/opsimath/`). Working notes for Claude
sessions are in [`CLAUDE.md`](CLAUDE.md).

`~/projects/isfdb-adapter` (a separate Python/FastAPI service in front of
a self-hosted ISFDB mirror) is opsimath's main bibliographic source, over
HTTP; Open Library fills its gaps.
