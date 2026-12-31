# New books by the authors in the catalogue — read, owned, wanted, any
# status — from the ISFDB mirror, for the morning digest's "New books by
# your authors" (Mark, 2026-12-06; replaced an aswarm pipeline that
# scraped ISFDB's forthcoming-books page for everyone's). Each book once:
# recorded as a "new_release" CatalogueEvent, which the digest posts.
#
# A new book is a new ISFDB title record dated in the last LOOKBACK (ISFDB
# often enters a book weeks after it's out) or forthcoming, and not:
# - an omnibus (old novels repackaged: The Complete Earthsea);
# - credited only to "uncredited" and the like (anthologies with no
#   editor named, which a catalogue author's "uncredited" matched);
# - in another language;
# - a variant of an English title (a retitling) or of an original more
#   than TRANSLATION_AGE years older (a new translation of an old book) —
#   a new English translation of a recent book is new (Solvej Balle's
#   On the Calculation of Volume V);
# - a chapbook of a story OLD years older (Edmond Hamilton's 1930s
#   stories, reissued one to a chapbook);
# - by authors who all died OLD years before it (reprints again).
# Already in the catalogue: not news.
class NewReleases
  LOOKBACK = 30.days
  KINDS = { "NOVEL" => nil, "COLLECTION" => "collection", "ANTHOLOGY" => "anthology",
            "CHAPBOOK" => "novella", "NONFICTION" => "non-fiction" }.freeze
  PLACEHOLDERS = %w[uncredited anonymous various unknown].freeze
  OLD = 2
  TRANSLATION_AGE = 10
  KIND = "new_release"

  def self.run(client: Isfdb::Client.new, today: Date.current) = new(client:, today:).run

  def initialize(client:, today:)
    @client = client
    @today = today
  end

  # -> number of new books recorded
  def run
    rows = @client.releases(author_ids: authors.keys, since: @today - LOOKBACK) or return 0
    known = WorkIdentifier.where(id_type: "isfdb_title").pluck(:value).to_set
    announced = CatalogueEvent.where(kind: KIND).pluck(Arel.sql("details->>'isfdb_title_id'")).to_set

    rows.count do |row|
      id = row["_isfdb_title_id"].to_s
      next false if known.include?(id) || announced.include?(id) || !new_book?(row)
      next false if self.class.known?(row["title"], names_of(row))

      CatalogueEvent.record(kind: KIND, origin: "new_releases", summary: line(row),
                            details: { "isfdb_title_id" => id, "title" => row["title"], "authors" => names_of(row), "date" => row["date"] })
    end
  end

  # In the catalogue (wanted from another provider before ISFDB had it, say),
  # or announced already, whichever provider it came from: by title and an
  # author's surname.
  def self.known?(title, authors)
    key = WorkMatcher.key(WorkMatcher.short(title))
    surnames = authors.map { |a| WorkMatcher.surname(a) }
    return true if CatalogueEvent.where(kind: KIND).pluck(:details).any? do |d|
      WorkMatcher.key(WorkMatcher.short(d["title"])) == key && (d["authors"].blank? || d["authors"].any? { |a| surnames.include?(WorkMatcher.surname(a)) })
    end

    ids = Contributor.pluck(:id, :name).filter_map { |id, name| id if surnames.include?(WorkMatcher.surname(name)) }
    Work.books.joins(:work_contributors).where(work_contributors: { contributor_id: ids, role: "author" }).distinct.pluck(:title)
        .any? { |t| WorkMatcher.key(WorkMatcher.short(t)) == key }
  end

  def new_book?(row)
    year = year(row["date"])
    names = Array(row["authors"]).map { |a| a["name"].to_s }
    return false unless KINDS.key?(row["type"]) && year
    return false if names.all? { |n| PLACEHOLDERS.include?(n.downcase) }
    return false unless row["language"].blank? || row["language"] == "eng"
    if row["variant_of"]
      return false if row["variant_of_language"].blank? || row["variant_of_language"] == "eng"
      return false if year(row["variant_of_date"]).to_i < year - TRANSLATION_AGE
    end
    return false if row["type"] == "CHAPBOOK" && (contents = year(row["contents_first_date"])) && contents < year - OLD

    deaths = Array(row["authors"]).map { |a| year(a["died_date"]) }
    deaths.none?(&:nil?) && deaths.any? ? deaths.max >= year - OLD : true
  end

  # "[Title](ISFDB) by Author — 13 Oct 2026 · collection"; the catalogue's
  # name for a pen name ISFDB credits under another (Claire North, as
  # Catherine Webb).
  def line(row)
    credited = Array(row["authors"]).map { |a| a["name"] }
    mine = Array(row["matched_author_ids"]).filter_map { |id| authors[id.to_s] }.uniq
    by = mine.empty? || (mine - credited).empty? ? credited.to_sentence : "#{mine.to_sentence} (as #{credited.to_sentence})"
    url = "https://www.isfdb.org/cgi-bin/title.cgi?#{row['_isfdb_title_id']}"
    [ "[#{row['title']}](#{url}) by #{by} — #{when_out(row['date'])}", KINDS[row["type"]] ].compact.join(" · ")
  end

  private

  # ISFDB author id => the catalogue's name for them
  def authors
    @authors ||= Contributor.joins(:work_contributors).where(work_contributors: { role: "author" }).distinct
                            .each_with_object({}) { |c, h| (id = c.external_ids.to_h["isfdb"].presence) && h[id.to_s] ||= c.name }
  end

  # Everyone it's credited to, and the catalogue's own names for them.
  def names_of(row)
    (Array(row["authors"]).map { |a| a["name"] } + Array(row["matched_author_ids"]).filter_map { |id| authors[id.to_s] }).uniq
  end

  def year(date) = date.to_s[/\A\d{4}/]&.to_i&.then { |y| y.between?(1, 9998) ? y : (y == 9999 ? @today.year : nil) }

  # "13 Oct 2026", "Oct 2026", "2026"; ahead: "out 12 Jan 2027"; ISFDB's
  # 9999: "forthcoming".
  def when_out(date)
    return "forthcoming" if date.to_s.start_with?("9999")

    parts = date.to_s.split("-").map(&:to_i)
    shown = ReleaseDate.label(date)
    Date.new(parts[0], parts[1] || 12, parts[2] || 1) > @today ? "out #{shown}" : shown
  rescue Date::Error
    date.to_s
  end
end
