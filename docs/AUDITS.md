# Audits

Once a month, one area of opsimath is read afresh: the code against what it's
meant to do, and against the real data. Set up 2026-12-30 (Mark), after reading
the nightly jobs for what a third provider would change found faults already
there with two: a book could be added twice, an empty answer could delete a
book's stored editions, and eleven covers were stuck. Each change had been
tested on its own; nobody had asked what it did to everything around it.

A task arrives each month ("Monthly audit"), and the agent does this.

## Which area

The one audited longest ago; never audited goes first, in this order.

| Area | What it covers | Last audited |
|---|---|---|
| Adding and changing books | search, add, change edition, wants, the relink cascade, authors, series | 2027-01-02 |
| Wants and collecting | lines, series, lists, wishlist, printing choices | never |
| Bargain hunting | eBay sweeps, identifying a printing, finds | never |
| Pocket app | the snapshot, scanning, offline search, against the web's data | never |
| Selling | reading photos, listing, sales against copies | never |
| Magazines | issues, gaps, offers | never |
| Reading, reviews and decisions | readings, reviews, the pending queue | never |
| Nightly jobs and providers | `config/recurring.yml`, known editions, anchored refresh, covers | 2026-12-30 |

## How

1. Read the area's doc, then its code, jobs first. Write down what must always
   hold ("a book is in the catalogue once", "a cover Mark chose is never
   replaced").
2. **Check each against production, reading only.** Count the exceptions and
   look at real ones. The stuck covers showed up this way, not in the code.
3. Ask of each job and service: what if it runs twice, or not at all? What if
   the other side answers with nothing, or with an error as a success? What if
   one step fails: do the rest run, and who is told? What runs before it, and
   does it need what runs after?
4. Look for rules written for one provider that should hold for all, the same
   rule written twice, docs that no longer match, and code nothing uses.
5. Before calling something a fault, reproduce it with a failing test, or show
   the rows.

## What comes out

- **Fixes as draft pull requests**, one subject each, with a test, and a dry
  run of what changes in production. **Never merged by the audit**: Mark says.
  Production data isn't written.
- **A short report on the task, then a task for Mark** (`++ennui2342`): what was
  found, worst first, in plain words, with the pull requests; what was checked
  and found sound; anything that needs a decision. "Nothing found" is a result.
- The date in the table above, in one of those pull requests (or its own).

At most about five findings fixed a month. List the rest rather than rush them.
