# opsimath

Mark's personal SF book catalogue: books, editions, reading, reviews,
wishlist, bargain hunting. Rails 8.1 / Ruby 4.0, ViewComponent, Tailwind,
Solid Queue (no Redis), Postgres 18. One user. **It's live**: `master`
deploys straight to production, and the data holds Mark's hand edits, so
there is no rebuilding it from source.

The `docs/` files are the design record — read the relevant one before
changing an area, and update it in the same change:

| Doc | Covers |
|---|---|
| `CATALOG.md` | Adding books, editions, ISFDB/Open Library links, the relink cascade, titles, nightly jobs |
| `DATA_MODEL.md` | Work / Edition / Copy and the rest |
| `DESIGN_SYSTEM.md`, `UI_PRINCIPLES.md` | UI tokens and components; check new screens against them |
| `MOBILE.md` | The offline "pocket" PWA (shelf photos from a shop are the `/shop` skill instead) |
| `LISTS.md`, `BARGAIN_HUNTING.md`, `AUTHORITY_CONTROL.md`, `HOME.md` | Those features |
| `SELLING.md` | Selling duplicates and replaced copies on eBay |
| `MAGAZINES.md` | Magazines, their issues and gaps (being built) |
| `INTEGRATIONS.md` | Goodreads (historical — its RSS is gone; opsimath is now the catalogue) |
| `STAGING.md` | The UAT stack |
| `AUDITS.md` | The monthly audit: which area is next, and how |
| `PHILOSOPHY.md` | Why things are the way they are |

## Working in it

Everything runs in Docker (`docker compose`, dev stack on :3000):

```sh
docker compose run --rm web bin/rails test          # unit/integration (~800 tests)
docker compose run --rm web bin/rails test:system   # browser tests
docker compose run --rm web bin/rubocop             # must be clean: CI fails on lint
docker compose run --rm web bin/brakeman --no-pager
```

Every job needs a test that runs it (`TheJob.perform_now`, through its real
services; `JobTestHelper` stubs eBay and ISFDB): CI fails without one
(`every_job_is_run_test.rb`). WantPrintingsJob crashed on all 169 runs
before 2026-12-25 with only a test that it was queued.

Tests use WebMock: real HTTP is disabled, so stub ISFDB
(`ENV["ISFDB_ADAPTER_URL"]`), Open Library, eBay and Discord.

**UAT** (`bin/uat`, :3001) runs the production image as
`RAILS_ENV=staging` on a copy of the prod database. Use it to check a
change before pushing, especially markup: render it at phone width
(390px) as well as desktop. Sign in with a
throwaway user (`uat-claude@example.test`) and delete it afterwards.

**Before a change that adds a provider, a job, or a new kind of data, ask
what it does to everything around it**, and tell Mark before building:

- Which nightly jobs (`config/recurring.yml`) and services will pick it up
  without being told? List them from the code, not from memory.
- What runs before and after it, and does the order still work?
- What if it answers with nothing, or fails half way?
- What do the rules already in place do to it, and it to them? Count what
  would change in production (a dry run, reading only).

Mark asked this of a third provider (2026-12-30), and it found five faults
already live. State rules for every provider, never for one.

## Shipping

Push to `master` → CI (lint, tests, system tests, Brakeman, bundler-audit)
→ `build.yml` builds `ghcr.io/ennui2342/opsimath:1.YYYYMMDD.N` only if CI
passed → Flux rolls it out. No deploy tickets are needed for opsimath.
The Mac's `github-schedule` pipeline (agents repo) also starts CI every
Wednesday 12:35 UK with `patch_rebuild`; that build skips
the layer cache, so both images are rebuilt with current Debian/Python
security packages and redeploy with the same code (every shipping
Dockerfile stage runs `apt-get upgrade`; keep it that way). A
change isn't done until the new tag is running:

```sh
kubectl -n opsimath get deploy opsimath-web -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl -n opsimath rollout status deploy/opsimath-web
kubectl -n opsimath rollout status deploy/opsimath-worker
```

- CI sometimes fails on a newly published security advisory (Puma,
  Brakeman, Ruby itself): update the gem or Ruby version and push again.
- The system tests occasionally time out in CI: rerun the failed job.
- Another Claude session may be working in this same checkout. Don't
  commit or stash changes you didn't make.

## Production

- Reading prod is fine: `kubectl -n opsimath exec deploy/opsimath-worker -c opsimath-worker -- bin/rails runner '…'`,
  logs, `flux get`.
- **Writing prod data needs Mark's say-so for that specific change.**
  Show what will change (a dry run) first.
- Before a migration, take a verified `pg_dump` backup.
- Never merge two works without checking their editions are the same
  ISFDB title record.
- This session can't change the cluster or the k8s repo
  (`~/projects/k8s`): a hook blocks it. Anything there — including
  isfdb-adapter deploys and mirror config — goes to the k8s agent as a
  `tm` task (see the `agent-orchestrator` skill).

## ISFDB and the catalogue

- ISFDB comes through Mark's own mirror and adapter (`~/projects/isfdb-adapter`,
  a separate repo deployed via `tm`). Open Library fills gaps.
- **Terminology — keep it exact, Mark relies on it:** an *ISFDB
  publication* is a printing; an *ISFDB title record* is ISFDB's work.
  Say "the work's title" and "the edition's title", never just "title".
  Don't invent new terms ("ISFDB books").
- Mark sets each edition to its ISFDB publication; the work's links,
  title, type, year, authors and series then follow from that
  publication's title record (`Isfdb::WorkLinks#cascade`). There is no
  "fix it later" queue. When you add or change a cascade step, apply it to
  works relinked before the change, as part of that change.
- A work's title follows ISFDB's main title record (Mark can override in
  the cog); the edition shows the title it was printed under.
- Copies are internal: the UI shows editions, never copies.
- Every book list uses the shared cards (`Ui::EditionCardComponent`, with a
  twin in the pocket app's `pocket.js` — change both together).
- Title matching goes through one fold, `TitleWords` — use it rather
  than writing another.

## Schedules

Nightly jobs (`config/recurring.yml`) are UK time (`Europe/London`) and
run 02:00–05:00 — never 22:00–02:00 (cluster agent upgrades) or
05:10–05:55 (node reboots). A test enforces this. The k8s repo's
`SCHEDULE.md` is the cluster-wide timetable.

## Style

Match the surrounding code: comments say *why*, often with the real case
and date that prompted them ("New Worlds 4, 2026-11-15"); commit messages
are plain prose about what was wrong and what changed. Prefer fixing the
cause over adding a special case.
