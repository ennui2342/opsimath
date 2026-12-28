// opsimath pocket — offline shop-lookup PWA client (docs/MOBILE.md).
// Downloads the snapshot.sqlite3, keeps it in IndexedDB, queries it with
// sql.js. No framework.
(() => {
  "use strict";
  const cfg = window.__pocket || {};
  const els = {
    status: document.getElementById("status"),
    q: document.getElementById("q"),
    scan: document.getElementById("scan"),
    results: document.getElementById("results"),
    empty: document.getElementById("empty"),
    form: document.getElementById("search"),
    scanner: document.getElementById("scanner"),
    cam: document.getElementById("cam"),
    scanhint: document.getElementById("scanhint"),
    scanclose: document.getElementById("scanclose"),
  };

  // --- tiny IndexedDB key/value store -------------------------------------
  const idb = {
    open() {
      return new Promise((resolve, reject) => {
        const r = indexedDB.open("pocket", 1);
        r.onupgradeneeded = () => r.result.createObjectStore("kv");
        r.onsuccess = () => resolve(r.result);
        r.onerror = () => reject(r.error);
      });
    },
    async get(key) {
      const db = await this.open();
      return new Promise((resolve, reject) => {
        const t = db.transaction("kv").objectStore("kv").get(key);
        t.onsuccess = () => resolve(t.result);
        t.onerror = () => reject(t.error);
      });
    },
    async set(key, value) {
      const db = await this.open();
      return new Promise((resolve, reject) => {
        const t = db.transaction("kv", "readwrite").objectStore("kv").put(value, key);
        t.onsuccess = () => resolve();
        t.onerror = () => reject(t.error);
      });
    },
  };

  const norm = (s) =>
    (s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();

  const esc = (s) =>
    String(s == null ? "" : s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

  // Snake-case enum value -> display text, matching Rails' String#humanize
  // closely enough for format/format_detail ("mass_market" -> "Mass market").
  const humanize = (s) => {
    const t = String(s == null ? "" : s).replace(/_/g, " ").trim();
    return t ? t[0].toUpperCase() + t.slice(1) : t;
  };

  // A raw string -> ISBN-13, or null. Accepts an ISBN-13 as-is and converts a
  // 10-digit ISBN (matches lib/isbn.rb's to_13: 978 prefix, recomputed check).
  const toIsbn13 = (raw) => {
    const s = (raw || "").replace(/[^\dXx]/g, "").toUpperCase();
    if (/^\d{13}$/.test(s)) return s;
    if (!/^\d{9}[\dX]$/.test(s)) return null;
    const core = "978" + s.slice(0, 9);
    let sum = 0;
    for (let i = 0; i < 12; i++) sum += +core[i] * (i % 2 ? 3 : 1);
    return core + ((10 - (sum % 10)) % 10);
  };

  const setStatus = (text, cls = "") => {
    els.status.textContent = text;
    els.status.className = "status" + (cls ? " " + cls : "");
  };

  const needsRelink = () => {
    els.status.className = "status error";
    els.status.innerHTML = 'session expired — <a href="' + esc(cfg.resetUrl || "") + '">re-link</a>';
  };

  const ago = (iso) => {
    if (!iso) return "never";
    const s = Math.round((Date.now() - new Date(iso)) / 1000);
    if (s < 90) return "just now";
    if (s < 5400) return Math.round(s / 60) + " min ago";
    if (s < 129600) return Math.round(s / 3600) + " h ago";
    return Math.round(s / 86400) + " d ago";
  };

  let SQL = null;
  let db = null;
  let generatedAt = null;

  async function openDb(bytes) {
    if (db) db.close();
    db = new SQL.Database(new Uint8Array(bytes));
  }

  // --- sync -------------------------------------------------------------
  async function token() {
    return (await idb.get("apiToken")) || cfg.apiToken;
  }

  async function sync({ force = false } = {}) {
    if (!navigator.onLine) {
      setStatus(`offline · snapshot ${ago(generatedAt)}`);
      return;
    }
    const auth = { Authorization: "Bearer " + (await token()) };
    try {
      setStatus("checking…", "busy");
      // Not waiting long: with signal but no route to the server, the
      // status would sit at "checking…".
      const vres = await fetch(cfg.versionUrl, { headers: auth, cache: "no-store", signal: AbortSignal.timeout(8000) });
      if (vres.status === 401) return needsRelink();
      if (vres.status === 404) return setStatus("no snapshot published yet", "error");
      if (!vres.ok) throw new Error("version " + vres.status);
      const meta = await vres.json();
      const localVersion = await idb.get("version");

      if (!force && db && localVersion === meta.version) {
        setStatus(`synced · updated ${ago(generatedAt)}`);
        return;
      }

      setStatus("downloading…", "busy");
      const sres = await fetch(cfg.snapshotUrl, { headers: auth, cache: "no-store" });
      if (!sres.ok) throw new Error("snapshot " + sres.status);
      const buf = await sres.arrayBuffer();

      await idb.set("snapshot", buf);
      await idb.set("version", meta.version);
      await idb.set("generatedAt", meta.generated_at);
      generatedAt = meta.generated_at;
      await openDb(buf);
      setStatus(`synced · updated ${ago(generatedAt)}`);
      runSearch();
    } catch (e) {
      console.error(e);
      // Online but the update didn't arrive (a download cut off part way,
      // 2026-11-27) isn't "offline": say so, and that a tap retries.
      const why = navigator.onLine ? "update didn't download — tap to retry" : "offline";
      setStatus(db ? `${why} · snapshot ${ago(generatedAt)}` : `sync failed — ${navigator.onLine ? "tap to retry" : "retry when online"}`, "error");
    }
  }

  // --- queries -------------------------------------------------------
  // `sale` (on eBay / sold, 2026-12-15) and `narrator` (2026-12-20) and
  // `cover_pending` (2026-12-28) aren't
  // in a snapshot built before them: read without them from one of those
  // until the next sync.
  function editionsOf(entryId) {
    const cols = "id, format, format_detail, publisher, year, page_count, disposition, cover_artist, reading_status, isbn10, isbn13, isfdb, goodreads, thumb";
    let es;
    for (const extra of [", sale, narrator, cover_pending", ", sale, narrator", ", sale", ""]) {
      try { es = db.prepare(`SELECT ${cols}${extra} FROM editions WHERE entry_id = ?`); break; } catch (e) { es = null; }
    }
    es.bind([entryId]);
    const out = [];
    while (es.step()) out.push(es.getAsObject());
    es.free();
    return out;
  }

  function search(query) {
    const terms = norm(query).split(/\s+/).filter(Boolean);
    if (!db || terms.length === 0) return [];

    // A magazine's issues are found through the magazine (magazineHits).
    const where = terms
      .map(() => "(search_title LIKE ? OR search_author LIKE ? OR search_series LIKE ?)")
      .concat(magazines().length ? "id NOT IN (SELECT entry_id FROM magazine_issues WHERE entry_id IS NOT NULL)" : [])
      .join(" AND ");
    const binds = terms.flatMap((t) => ["%" + t + "%", "%" + t + "%", "%" + t + "%"]);

    const stmt = db.prepare(
      `SELECT id, kind, title, subtitle, authors, series, series_position, year, owned, wishlisted, isbn10, isbn13, goodreads, thumb
       FROM entries WHERE ${where} ORDER BY title LIMIT 40`
    );
    stmt.bind(binds);
    const rows = [];
    while (stmt.step()) rows.push(stmt.getAsObject());
    stmt.free();

    for (const row of rows) if (row.kind === "work") row.editions = editionsOf(row.id);
    return rows;
  }

  // --- magazines (docs/MAGAZINES.md) ----------------------------------
  // Absent from a snapshot built before 2026-12-29: then there are none.
  function all(sql, binds = []) {
    let stmt;
    try { stmt = db.prepare(sql); } catch (_) { return []; }
    stmt.bind(binds);
    const out = [];
    while (stmt.step()) out.push(stmt.getAsObject());
    stmt.free();
    return out;
  }

  const magazines = () => all("SELECT id, name, names, barcodes FROM magazines ORDER BY name");
  const issuesOf = (m) => all("SELECT * FROM magazine_issues WHERE magazine_id = ? ORDER BY id", [m.id]);

  // Periodicals::Search's twin: every word typed is the magazine's name, a
  // number or a date, so "Analog 3", a Panther anthology, isn't an issue.
  const DATE_WORDS = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
    "december", "spring", "summer", "autumn", "fall", "winter"];
  const FILLER = ["issue", "the", "of", "and", "magazine"];
  const COMMON = ["science", "fiction", "fact", "fantasy", "stories", "story", "sf"];
  const isNumber = (w) => /^\d+$/.test(w);
  const isDateWord = (w) => w.length >= 3 && DATE_WORDS.some((d) => d.startsWith(w));
  // TitleWords.fold, as far as a magazine needs it: "No. 94" is "94", "S.F." "sf".
  const foldWords = (s) =>
    norm(s).replace(/&/g, " and ").replace(/['’‘]/g, "").replace(/[^a-z0-9]+/g, " ")
      .replace(/\b(?:[a-z] )+[a-z]\b/g, (letters) => letters.replace(/ /g, ""))
      .replace(/\b(?:no|number|vol|volume|book) (?=\d)/g, "").trim().split(" ")
      .filter((w) => w && !FILLER.includes(w)).map((w) => (isNumber(w) ? String(Number(w)) : w));

  // The words that aren't the name's, or null if it isn't this name.
  function beyond(words, name) {
    const named = words.filter((w) => !isNumber(w) && name.some((n) => n.startsWith(w)));
    const rest = words.filter((w) => !named.includes(w));
    if (!named.length || rest.some((w) => !isNumber(w) && !isDateWord(w))) return null;
    return named.some((w) => !COMMON.includes(w)) || name.every((n) => named.includes(n)) ? rest : null;
  }

  function issueSays(issue, word, words) {
    const label = foldWords(issue.label);
    if (!isNumber(word)) return label.some((l) => l.startsWith(word));
    if ((issue.number || "").split(/\D+/).includes(word)) return true;
    if (word >= 1800 && word <= 2100) return issue.year === Number(word) || label.includes(word);
    return words.some((w) => !isNumber(w)) && label.includes(word);
  }

  const issuesAsked = (m, words) => issuesOf(m).filter((i) => words.every((w) => issueSays(i, w, words)));

  // -> [{ magazine, asked: words, issues }] for a search
  function magazineHits(query) {
    const words = foldWords(query);
    if (!db || !words.length) return [];
    return magazines().flatMap((m) => {
      const rests = m.names.split("\n").map((n) => beyond(words, foldWords(n))).filter(Boolean);
      if (!rests.length) return [];
      const asked = rests.sort((a, b) => a.length - b.length)[0];
      return [{ magazine: m, asked, issues: asked.length ? issuesAsked(m, asked) : [] }];
    });
  }

  // What a magazine's barcode is known by (Periodicals::Barcode.key's twin):
  // a 977 without the digits that change, or a US magazine's UPC. null for a
  // book's.
  function barcodeKey(raw) {
    const s = raw.trim().replace(/\s*\+?\s+\d{2}$/, "").replace(/[-\s]/g, "");
    if (/^977\d{10}$/.test(s)) return s.slice(0, 10);
    return (s.match(/^0?(\d{12})$/) || [])[1] || null;
  }

  // Whose barcode it is: the snapshot's, or as said on this phone.
  let saidBarcodes = {};
  const magazinesFor = (key) => magazines().filter((m) => (m.barcodes || "").split(" ").includes(key) || saidBarcodes[key] === m.id);

  function issueByIsbn(isbn13) {
    return all("SELECT * FROM magazine_issues WHERE ' ' || isbns || ' ' LIKE ?", ["% " + isbn13 + " %"])[0] || null;
  }

  function entryById(id) {
    const row = all("SELECT id, kind, title, authors, series, series_position, year, owned, wishlisted, isbn10, isbn13, goodreads, thumb FROM entries WHERE id = ?", [id])[0];
    if (row) row.editions = editionsOf(row.id);
    return row;
  }

  function byIsbn(ean) {
    const stmt = db.prepare(
      `SELECT e.id, e.kind, e.title, e.authors, e.series, e.series_position, e.year,
              e.owned, e.wishlisted, e.isbn10, e.isbn13, e.goodreads, e.thumb, i.edition_id AS matched
       FROM isbn_index i JOIN entries e ON e.id = i.entry_id WHERE i.isbn13 = ?
       ORDER BY (i.edition_id IS NULL), (e.owned = 0) LIMIT 1`
    );
    stmt.bind([ean]);
    const row = stmt.step() ? stmt.getAsObject() : null;
    stmt.free();
    if (row && row.kind === "work") row.editions = editionsOf(row.id);
    return row;
  }

  // English-group ISBN-10 publisher ranges [group, low, high, code length]
  // — Isbn::ENGLISH_PUBLISHER_RANGES's twin.
  const PUBLISHER_RANGES = [["0", 0, 19, 2], ["0", 200, 699, 3], ["0", 7000, 8499, 4], ["0", 85000, 89999, 5],
    ["0", 900000, 949999, 6], ["1", 0, 9, 2], ["1", 100, 399, 3], ["1", 4000, 5499, 4], ["1", 55000, 86979, 5]];

  // What stands in front of the add-on in an ISBN-10's first nine digits,
  // or null if the add-on can't be this ISBN's: its first four when the
  // add-on is digits 5–9 (Tor: 0-8125-5010-2 → 55010), its publisher
  // prefix when the add-on is its title part zero-padded (DAW:
  // 0-88677-299-0 → 00299). UpcLookup#prefix_for's twin.
  function prefixFor(first9, addOn) {
    if (first9.slice(4) === addOn) return first9.slice(0, 4);
    for (const [group, low, high, len] of PUBLISHER_RANGES) {
      if (first9[0] !== group) continue;
      const code = Number(first9.slice(1, 1 + len));
      if (code >= low && code <= high) {
        return first9.slice(1 + len).padStart(5, "0") === addOn ? first9.slice(0, 1 + len) : null;
      }
    }
    return null;
  }

  // A US mass-market's retail UPC + 5-digit add-on (docs/CATALOG.md,
  // "Scanning US mass-markets"): the snapshot's 978 ISBNs the add-on can
  // stand for (prefixFor), narrowed to the UPC publisher's ISBN prefix
  // where opsimath has learnt it (upc_prefixes; absent from older
  // snapshots). -> the matching ISBN-13s.
  function isbnsForUpc(upc, addOn) {
    const known = new Set();
    try {
      const p = db.prepare("SELECT prefix FROM upc_prefixes WHERE manufacturer = ?");
      p.bind([upc.slice(1, 6)]);
      while (p.step()) known.add(p.getAsObject().prefix);
      p.free();
    } catch (_) { /* a snapshot from before upc_prefixes */ }
    const stmt = db.prepare("SELECT DISTINCT isbn13 FROM isbn_index WHERE substr(isbn13, 1, 3) = '978'");
    const all = [];
    while (stmt.step()) {
      const isbn13 = stmt.getAsObject().isbn13;
      const front = prefixFor(isbn13.slice(3, 12), addOn);
      if (front) all.push([isbn13, front]);
    }
    stmt.free();
    // Keep to the publisher's known prefixes when any match; else all.
    // A fuller form of a known prefix counts (DAW: 0886 / 088677).
    const knownList = [...known];
    const narrowed = all.filter(([, front]) => knownList.some((k) => front.startsWith(k) || k.startsWith(front)));
    return (narrowed.length ? narrowed : all).map(([isbn13]) => isbn13);
  }

  // A wanted book's prices (docs/MOBILE.md, "Prices"): its target and
  // rule, and each cover the rule offers with its eBay going rate. Absent
  // from snapshots built before 2026-11-03 — then there's nothing to show.
  function wantOf(entryId) {
    try {
      const w = db.prepare("SELECT target_pence, rule FROM wants WHERE entry_id = ?");
      w.bind([entryId]);
      const want = w.step() ? w.getAsObject() : null;
      w.free();
      if (!want) return null;
      const c = db.prepare(
        "SELECT cover_id, summary, artists, favourite, chosen, median_pence, listing_count, cheapest_pence FROM covers WHERE entry_id = ?"
      );
      c.bind([entryId]);
      want.covers = [];
      while (c.step()) want.covers.push(c.getAsObject());
      c.free();
      return want;
    } catch (_) {
      return null;
    }
  }

  // Every cover printed under this ISBN — publishers reused ISBNs across
  // reprints with new covers (Grafton's Songs of Distant Earth), so a scan
  // can't always tell which cover is in hand.
  function coverIdsFor(isbn13, entryId) {
    try {
      const s = db.prepare("SELECT DISTINCT cover_id FROM cover_isbns WHERE isbn13 = ? AND entry_id = ?");
      s.bind([isbn13, entryId]);
      const ids = [];
      while (s.step()) ids.push(s.getAsObject().cover_id);
      s.free();
      return ids;
    } catch (_) {
      return [];
    }
  }

  // --- render -------------------------------------------------------
  const money = (p) => "£" + (p / 100).toFixed(2);
  const blobUrl = (bytes) =>
    bytes && bytes.length ? URL.createObjectURL(new Blob([bytes], { type: "image/webp" })) : null;

  // The one linkable-id map, mirroring EditionIdentifier::EXTERNAL_URL_BY_TYPE.
  // ISBNs deliberately don't link (no single right destination).
  const ID_URL = {
    isfdb: (v) => `https://www.isfdb.org/cgi-bin/pl.cgi?${encodeURIComponent(v)}`,
    goodreads: (v) => `https://www.goodreads.com/book/show/${encodeURIComponent(v)}`,
  };

  const idSpan = ([label, v, url]) =>
    `<span><b>${label}</b> ${url ? `<a href="${esc(url)}" target="_blank" rel="noopener">${esc(v)}</a>` : esc(v)}</span>`;

  // The mono identifier footer — same shape as Ui::EditionCardComponent on
  // the web (docs/DESIGN_SYSTEM.md "Edition card"): ISBNs on one line, the
  // linkable ids on the next.
  function idFooter(e) {
    const isbns = [["ISBN-13", e.isbn13], ["ISBN-10", e.isbn10]].filter(([, v]) => v);
    const links = [
      ["ISFDB", e.isfdb, e.isfdb && ID_URL.isfdb(e.isfdb)],
      ["Goodreads", e.goodreads, e.goodreads && ID_URL.goodreads(e.goodreads)],
    ].filter(([, v]) => v);
    if (!isbns.length && !links.length) return "";
    return (
      (isbns.length ? `<div class="ids">${isbns.map(idSpan).join("")}</div>` : "") +
      (links.length ? `<div class="ids">${links.map(idSpan).join("")}</div>` : "")
    );
  }

  // Copy disposition -> lozenge. Mirrors Copy::DISPOSITION_LABELS.
  const DISPOSITION = {
    owned: ["owned", "OWNED"], replaced: ["other", "REPLACED"], sold: ["other", "SOLD"],
    given_away: ["other", "GIVEN AWAY"], lost: ["other", "LOST"],
  };

  // Reading.status -> lozenge, mirrors Ui::EditionCardComponent#reading_badge
  // on the web (docs/DESIGN_SYSTEM.md, "Edition card") — "info"/"accent"
  // are the exact same variant names Ui::BadgeComponent uses, added
  // 2026-09-04 so Read/Reading stop colliding with Owned's green
  // (.pill.info blue, .pill.accent purple — pocket.css) and DNF/TBR's
  // neutral gray respectively.
  const READING = {
    reading: ["accent", "READING"], read: ["info", "READ"],
    dnf: ["default", "DNF"], tbr: ["default", "TBR"],
  };

  // 2026-09-04: same reorg as the web edition card — headline (bold, top)
  // promoted to publisher · year · pages, falling back to format when
  // that's all there is; a lozenge row (ownership, then reading status);
  // format + cover artist demoted to a muted detail line underneath.
  function editionCardHtml(e, matched) {
    const thumb = blobUrl(e.thumb);
    const publisherLine = [e.publisher, e.year, e.page_count ? e.page_count + " pages" : null].filter(Boolean).join(" · ");
    const formatText = humanize(e.format_detail || e.format) || "Edition";
    const headline = publisherLine || formatText;
    const detail = [formatText, e.cover_artist, e.narrator ? "read by " + e.narrator : null].filter(Boolean).join(" · ");
    // A copy on eBay or sold there: SaleItem.edition_label's words, as on
    // the web card — whose "Sold £7.99" says what a SOLD pill would.
    const salePill = e.sale ? ["other", e.sale.toUpperCase()] : null;
    const ownedPill = e.sale && e.sale.startsWith("Sold") && e.disposition === "sold" ? null : DISPOSITION[e.disposition];
    const readPill = READING[e.reading_status];
    return `<div class="edition${matched ? " matched" : ""}">
      ${thumb ? `<img src="${thumb}" alt="">` : e.cover_pending ? `<div class="noimg pending">Cover pending</div>` : `<div class="noimg">?</div>`}
      <div class="body">
        <div class="headline">${esc(headline)}${matched ? ` <span class="meta">· matched</span>` : ""}</div>
        ${ownedPill || salePill || readPill ? `<div class="pills">
          ${ownedPill ? `<span class="pill ${ownedPill[0]}">${ownedPill[1]}</span>` : ""}
          ${salePill ? `<span class="pill ${salePill[0]}">${esc(salePill[1])}</span>` : ""}
          ${readPill ? `<span class="pill ${readPill[0]}">${readPill[1]}</span>` : ""}
        </div>` : ""}
        <div class="meta">${esc(detail)}</div>
        ${idFooter(e)}
      </div>
    </div>`;
  }

  // A pure wishlist entry (no editions at all — see docs, "is a wishlist
  // item connected to an edition?": no) gets the same card shape as an
  // edition — same size/left-aligned image — but there's no
  // publisher/year/pages to headline with, so the WISHLIST lozenge just
  // takes that line's place, same pills-row styling an edition card's own
  // ownership/reading lozenges use (flush top-left — a first cut had this
  // right-justified, which read fine in isolation but on a real device
  // left it stranded at the far right of the screen since .body stretches
  // to the row's full width; fixed 2026-09-04). `idFooter` reuses the
  // exact same footer an edition card uses; a wishlist item never has an
  // isfdb id (nothing's been matched yet), but does carry isbn10/isbn13
  // and a goodreads id, which idFooter already renders fine given only
  // some of the fields it knows.
  function wishlistCardHtml(row) {
    const thumb = blobUrl(row.thumb);
    return `<div class="edition wishlist-card">
      ${thumb ? `<img src="${thumb}" alt="">` : `<div class="noimg">?</div>`}
      <div class="body">
        <div class="pills"><span class="pill wish">WISHLIST</span></div>
        ${idFooter(row)}
      </div>
    </div>`;
  }

  // A result: a plain-text head (title/series/author — no image; a work
  // and a wishlist item are laid out identically here), then one full
  // card per printing a copy has passed through (docs/MOBILE.md), or —
  // for a pure wishlist entry with no editions — one wishlistCardHtml
  // instead. A work that's *also* wishlisted (you own one printing but
  // still want another) keeps the compact inline WISHLIST lozenge here in
  // the head, since it already gets real edition cards below.
  // One cover's price line: "usually £10.45 · 18 listings · cheapest £3.37".
  // Under 3 listings there's no "usual" (Finds::MIN_LISTINGS) — just what
  // they cost: "1 listing: £32.16", "2 listings: £8.57–£12.43".
  function coverPriceText(c) {
    if (!c.listing_count) return "no eBay listings right now";
    if (c.listing_count < 3) {
      const lo = c.cheapest_pence, hi = 2 * c.median_pence - c.cheapest_pence; // median of 2 is their mean
      const range = c.listing_count === 1 || lo === hi ? money(lo) : money(lo) + "–" + money(hi);
      return `${c.listing_count} ${c.listing_count === 1 ? "listing" : "listings"}: ${range}`;
    }
    const parts = [];
    if (c.median_pence != null) parts.push("usually " + money(c.median_pence));
    parts.push(c.listing_count + (c.listing_count === 1 ? " listing" : " listings"));
    if (c.cheapest_pence != null && c.listing_count > 1) parts.push("cheapest " + money(c.cheapest_pence));
    return parts.join(" · ");
  }

  function coverLabel(c) {
    return (c.favourite ? "★ " : "") + [c.artists || "Artist unknown", c.summary].filter(Boolean).join(" · ");
  }

  // Under a wanted book: the scanned printing's cover(s) first (is this a
  // good price for *this* cover?), then the other covers being hunted —
  // covers with no listings folded into one line at the end.
  function pricesHtml(row, scanned) {
    if (!row.wishlisted) return "";
    const want = wantOf(row.id);
    if (!want) return "";
    if (want.rule === "buy_new") {
      return `<div class="prices"><div class="meta">Buy new — not hunting second-hand copies of this one</div></div>`;
    }
    const ids = scanned ? coverIdsFor(scanned, row.id) : [];
    const matched = want.covers.filter((c) => ids.includes(c.cover_id));
    const others = want.covers.filter((c) => c.chosen && !matched.includes(c));
    const priced = others.filter((c) => c.listing_count);
    const unpriced = others.filter((c) => !c.listing_count);
    const target = want.target_pence != null ? `<div class="meta">Your target: ${money(want.target_pence)}</div>` : "";
    const line = (c) => `<li><span class="cover">${esc(coverLabel(c))}</span><span class="meta">${esc(coverPriceText(c))}</span></li>`;
    const big = (c) => `<div class="cover">${esc(coverLabel(c))}</div>
      <div class="price">${esc(coverPriceText(c))}</div>
      ${c.chosen ? "" : `<div class="meta">Not a cover you're hunting</div>`}`;
    return `<div class="prices">
      ${matched.length === 1 ? `<div class="label">This printing on eBay</div>${big(matched[0])}` : ""}
      ${matched.length > 1 ? `<div class="label">This ISBN was used for ${matched.length} covers — check which you have</div>${matched.map(big).join("")}` : ""}
      ${scanned && !matched.length ? `<div class="meta">This printing isn't one of the covers being hunted</div>` : ""}
      ${target}
      ${priced.length ? `<div class="label">${matched.length ? "Other covers you're hunting" : "Covers you're hunting, on eBay"}</div><ul>${priced.map(line).join("")}</ul>` : ""}
      ${unpriced.length ? `<div class="meta">No listings right now: ${esc(unpriced.map((c) => [c.artists, c.summary].filter(Boolean).join(" · ")).join("; "))}</div>` : ""}
    </div>`;
  }

  function entryHtml(row, note, scanned) {
    const eds = row.editions || [];
    const wishlistOnly = row.wishlisted && eds.length === 0;

    return `
      ${note ? `<div class="meta alt">${esc(note)}</div>` : ""}
      <div class="title">${esc(row.title)}${row.series ? ` <span class="meta">— ${esc(row.series)}${row.series_position ? " #" + esc(row.series_position) : ""}</span>` : ""}</div>
      <div class="meta">${esc([row.authors, row.year].filter(Boolean).join(" · "))}</div>
      ${row.wishlisted && !wishlistOnly ? `<span class="pill wish">WISHLIST</span>` : ""}
      ${wishlistOnly ? wishlistCardHtml(row) : ""}
      ${pricesHtml(row, scanned)}
      ${eds.map((e) => editionCardHtml(e, row.matched && e.id === row.matched)).join("")}`;
  }

  // Issue.status -> lozenge. An ebook doesn't fill a gap.
  const ISSUE = {
    owned: ["owned", "OWNED"], wanted: ["wish", "WANTED"], missing: ["neither", "NOT OWNED"],
    ebook: ["default", "EBOOK ONLY"], not_wanted: ["default", "NOT INTERESTED"],
  };
  const issuePill = (i) => `<span class="pill ${ISSUE[i.status][0]}">${ISSUE[i.status][1]}</span>`;

  // "1–93, 95, 97–120": a hundred gaps on a line or two.
  function ranges(issues) {
    const ns = [...new Set(issues.flatMap((i) => (i.number || "").split(/\D+/).filter(Boolean).map(Number)))].sort((a, b) => a - b);
    const out = [];
    for (const n of ns) {
      const last = out[out.length - 1];
      if (last && n === last[1] + 1) last[1] = n;
      else out.push([n, n]);
    }
    return out.map(([a, b]) => (a === b ? a : `${a}–${b}`)).join(", ");
  }

  // Analog goes by volume, so its issues are asked for by date and what he
  // has is told by year: "1975 (3), 1976 (1)".
  const byDate = (m) => { const all = issuesOf(m); return all.filter((i) => i.number).length < all.length / 2; };
  function years(issues) {
    const counts = {};
    for (const i of issues) if (i.year) counts[i.year] = (counts[i.year] || 0) + 1;
    return Object.entries(counts).map(([year, n]) => `${year} (${n})`).join(", ");
  }

  function magazineHead(m) {
    const dated = byDate(m);
    const by = (status) => issuesOf(m).filter((i) => i.status === status);
    const owned = by("owned"), wanted = by("wanted"), missing = [...by("missing"), ...by("ebook")];
    const line = (label, issues) => {
      const text = dated ? years(issues) : ranges(issues);
      return text ? `<div class="gaps"><b>${label}</b> ${esc(text)}</div>` : "";
    };
    const counts = [`you own ${owned.length} of ${owned.length + wanted.length + missing.length}`, wanted.length ? `${wanted.length} wanted` : null, `${missing.length} missing`];
    return `<div class="title">${esc(m.name)}</div>
      <div class="meta">Magazine · ${counts.filter(Boolean).join(" · ")}</div>
      ${line("Own", owned)}${line("Want", wanted)}${dated ? `<div class="meta">Add a year or a date to see its issues: 1975, April 1975</div>` : line("Missing", missing)}`;
  }

  // One issue asked for: its edition's card if it's his, else whether he
  // wants it. Several (a year): a line each.
  function issuesHtml(issues) {
    if (issues.length > 1) {
      return `<ul class="issues">${issues.slice(0, 60).map((i) => `<li><span>${esc(i.name)}</span>${issuePill(i)}</li>`).join("")}</ul>`;
    }
    const issue = issues[0];
    const entry = ["owned", "ebook"].includes(issue.status) && issue.entry_id && entryById(issue.entry_id);
    return entry ? entryHtml(entry) : `<div class="title">${esc(issue.name)}</div><div class="pills">${issuePill(issue)}</div>`;
  }

  function hitHtml({ magazine, asked, issues }) {
    if (!asked.length) return magazineHead(magazine);
    return issues.length ? issuesHtml(issues) : `<div class="title">${esc(magazine.name)}</div><div class="meta">no issue “${esc(asked.join(" "))}” known</div>`;
  }

  // A magazine's barcode scanned: the issue's number is typed.
  function renderBarcode(key) {
    const known = magazinesFor(key);
    clearResults();
    els.empty.hidden = true;
    if (known.length === 1) return askIssue(known[0]);
    const box = el("entry", `<div class="title">Which magazine is it?</div>
      <div class="meta">${key.length === 12 ? "Or a US paperback: type the five digits over its small barcode after the UPC." : "You'll be asked once."}</div>
      <div class="choices">${(known.length ? known : magazines()).map((m) => `<button type="button" data-id="${m.id}">${esc(m.name)}</button>`).join("")}</div>`);
    box.addEventListener("click", async (e) => {
      const m = magazines().find((x) => String(x.id) === e.target.dataset.id);
      if (!m) return;
      saidBarcodes[key] = m.id;
      await idb.set("magazineBarcodes", saidBarcodes);
      clearResults();
      askIssue(m);
    });
    els.results.appendChild(box);
  }

  function askIssue(m) {
    const [mode, eg] = byDate(m) ? ["text", "April 1975"] : ["numeric", "257"];
    const box = el("entry", `<label class="ask"><span>${esc(m.name)}: which issue?</span>
      <input type="text" inputmode="${mode}" placeholder="${eg}" autocomplete="off"></label><div class="answer">${magazineHead(m)}</div>`);
    const input = box.querySelector("input"), answer = box.querySelector(".answer");
    input.addEventListener("input", () => {
      const asked = foldWords(input.value);
      answer.innerHTML = hitHtml({ magazine: m, asked, issues: asked.length ? issuesAsked(m, asked) : [] });
    });
    els.results.appendChild(box);
    input.focus();
  }

  function el(cls, html) {
    const d = document.createElement("div");
    d.className = cls;
    d.innerHTML = html;
    return d;
  }

  function clearResults() {
    els.results.querySelectorAll("img[src^=blob]").forEach((i) => URL.revokeObjectURL(i.src));
    els.results.innerHTML = "";
  }

  function render(rows, hits = []) {
    clearResults();
    els.empty.hidden = rows.length + hits.length > 0 || norm(els.q.value) === "";
    for (const hit of hits) els.results.appendChild(el("entry", hitHtml(hit)));
    for (const row of rows) els.results.appendChild(el("entry", entryHtml(row)));
  }

  // A single-ISBN result (from a scan or a typed ISBN): one entry, or NEITHER.
  // A scanned or typed UPC + add-on: each of Mark's books it could be.
  function renderUpc(upc, addOn) {
    const isbns = isbnsForUpc(upc, addOn);
    const rows = isbns.map((isbn) => [isbn, byIsbn(isbn)]).filter(([, row]) => row);
    const seen = new Set();
    const unique = rows.filter(([, row]) => !seen.has(row.id) && seen.add(row.id));
    if (unique.length === 0) return renderLookup(`UPC ${upc} ${addOn}`, null);
    clearResults();
    els.empty.hidden = true;
    unique.forEach(([isbn, row]) => {
      const note = row.kind === "work" && !row.matched ? "you own a different edition:" : null;
      els.results.appendChild(el("entry", entryHtml(row, note, isbn)));
    });
  }

  function renderLookup(code, row) {
    clearResults();
    els.empty.hidden = true;
    if (row) {
      // A work-level hit with no matched edition = you own a *different*
      // printing than the one just scanned.
      const note = row.kind === "work" && !row.matched ? "you own a different edition:" : null;
      els.results.appendChild(el("entry", entryHtml(row, note, code)));
    } else if (issueByIsbn(code)) {
      els.results.appendChild(el("entry", issuesHtml([issueByIsbn(code)])));
    } else {
      els.results.appendChild(el("entry neither", `
        <div class="head">
          <div class="noimg">✕</div>
          <div class="body">
            <div class="title">Not in your collection</div>
            <div class="meta">${esc(code)} — not owned, not on your wishlist</div>
            <span class="pill neither">NEITHER</span>
          </div>
        </div>`));
    }
  }

  let searchTimer = null;
  function runSearch() {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => {
      const raw = els.q.value.trim();
      const typedUpc = raw.match(/^(\d{12})\s*\+?\s*(\d{5})$/);
      if (typedUpc) return renderUpc(typedUpc[1], typedUpc[2]);
      const barcode = barcodeKey(raw);
      if (barcode) return renderBarcode(barcode);
      // Only treat the query as an ISBN when it's nothing but ISBN characters —
      // a title with a number in it still goes to text search.
      if (/^[\dXx\s-]+$/.test(raw)) {
        const isbn13 = toIsbn13(raw);
        if (isbn13) return renderLookup(isbn13, byIsbn(isbn13));
      }
      render(search(els.q.value), magazineHits(raw));
    }, 120);
  }

  // --- barcode scanner --------------------------------------------
  // Reads through scan.js (zxing-cpp in WebAssembly, cached for offline),
  // shared with the web app's scanner: an ISBN, or a US mass-market's UPC
  // with its 5-digit add-on (docs/CATALOG.md, "Scanning US mass-markets").
  const ADD_ON_WAIT = 12; // polls (~3s) to wait for an add-on after a bare UPC
  let stream = null;
  let scanPoll = null;
  let scanBusy = false;
  let bareUpc = null;
  let confirm = null;

  async function openScanner() {
    if (!db) return setStatus("no snapshot yet — connect once first", "error");
    try {
      window.OpsimathScan.prepare(cfg.zxingWasmUrl);
      bareUpc = null;
      confirm = window.OpsimathScan.confirmer();
      stream = await navigator.mediaDevices.getUserMedia(window.OpsimathScan.CAMERA);
      els.cam.srcObject = stream;
      await els.cam.play();
      els.scanner.hidden = false;
      els.scanhint.textContent = "point at the barcode";
      scanPoll = setInterval(pollBarcode, 250);
    } catch (e) {
      console.error(e);
      closeScanner();
      setStatus(e && e.name === "NotAllowedError" ? "camera permission denied" : "camera unavailable", "error");
    }
  }

  async function pollBarcode() {
    if (scanBusy || els.scanner.hidden || !els.cam.videoWidth) return;
    scanBusy = true;
    try {
      const code = window.OpsimathScan.interpret(await window.OpsimathScan.readFrame(els.cam));
      const confirmed = confirm(code);
      if (confirmed && confirmed.kind === "isbn") {
        closeScanner();
        els.q.value = "";
        renderLookup(confirmed.isbn, byIsbn(confirmed.isbn));
      } else if ((confirmed && confirmed.kind === "magazine") || (code && code.kind === "upc" && !code.addOn && magazinesFor(code.upc).length)) {
        closeScanner();
        els.q.value = "";
        renderBarcode(barcodeKey(code.code || code.upc));
      } else if (confirmed && confirmed.kind === "upc") {
        // Searched at once (HD video, two matching reads); what was read stays
        // in the box, so a wrong add-on can be corrected and searched again.
        closeScanner();
        els.q.value = confirmed.upc + " " + confirmed.addOn;
        renderUpc(confirmed.upc, confirmed.addOn);
      } else {
        if (code && code.kind === "upc") bareUpc = bareUpc || { upc: code.upc, polls: 0 };
        if (bareUpc && ++bareUpc.polls > ADD_ON_WAIT) {
          // The add-on wouldn't read: the UPC into the box, for its five
          // digits to be typed after it, or its magazine to be picked.
          closeScanner();
          renderBarcode(bareUpc.upc);
          els.q.value = bareUpc.upc + " ";
          els.q.focus();
          setStatus("a book? type the five digits over the small barcode beside the UPC", "error");
        }
      }
    } catch (_) { /* transient decode errors are normal */ }
    finally { scanBusy = false; }
  }

  function closeScanner() {
    els.scanner.hidden = true;
    clearInterval(scanPoll);
    if (stream) stream.getTracks().forEach((t) => t.stop());
    stream = null;
  }

  // --- boot ----------------------------------------------------------
  async function boot() {
    if ("serviceWorker" in navigator && cfg.serviceWorkerUrl) {
      // If a controller is already in place, a later controllerchange means a
      // new version has taken over — reload once so the page runs fresh code.
      // (Skipped on the very first visit, where no-controller -> controller
      // fires the same event without an update having happened.)
      if (navigator.serviceWorker.controller) {
        let reloading = false;
        navigator.serviceWorker.addEventListener("controllerchange", () => {
          if (reloading) return;
          reloading = true;
          window.location.reload();
        });
      }
      navigator.serviceWorker.register(cfg.serviceWorkerUrl, { scope: cfg.scope }).catch(console.error);
    }
    // Ask the browser to keep our storage (the snapshot + token) off the
    // eviction list. Installed PWAs usually get this for free; asking is
    // harmless and covers the in-browser case too.
    navigator.storage?.persist?.().catch(() => {});
    if (cfg.apiToken) await idb.set("apiToken", cfg.apiToken);

    setStatus("loading…", "busy");
    SQL = await initSqlJs({ locateFile: () => cfg.sqljsWasmUrl });

    saidBarcodes = (await idb.get("magazineBarcodes")) || {};
    const [bytes, ga] = await Promise.all([idb.get("snapshot"), idb.get("generatedAt")]);
    generatedAt = ga || null;
    if (bytes) {
      await openDb(bytes);
      setStatus(`snapshot ${ago(generatedAt)} · checking…`, "busy");
    }

    els.q.addEventListener("input", runSearch);
    els.form.addEventListener("submit", (e) => { e.preventDefault(); runSearch(); });
    els.status.addEventListener("click", () => sync({ force: true }));
    window.addEventListener("online", () => sync());

    if (window.isSecureContext && navigator.mediaDevices && typeof WebAssembly === "object" && window.OpsimathScan) {
      els.scan.hidden = false;
      els.scan.addEventListener("click", openScanner);
      els.scanclose.addEventListener("click", closeScanner);
    }

    await sync();
  }

  boot().catch((e) => { console.error(e); setStatus("failed to start", "error"); });
})();
