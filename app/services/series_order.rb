# The order of a series' books, the bigger ones included (docs/CATALOG.md,
# "Series pages"; agreed with Mark 2026-12-29):
#
# 1. ISFDB's numbers, in a single series.
# 2. For a series made of others: one after another, where ISFDB numbers them
#    (Shannara Universe), what it doesn't number following.
# 3. Where it numbers none of them (Vorkosigan, Dune, Foundation: 41% of
#    them), by publication, and the page says so.
#
# Omnibuses and companions ISFDB gives no number go last. Mark's own order, if
# he's set one, beats all of it (`apply`).
class SeriesOrder
  LAST = "9999".freeze # undated, or ISFDB's 8888: announced, never published

  attr_reader :entries

  # `tree`: ISFDB's series beneath `root`, id => { "parent_id", "parent_position" }.
  def initialize(entries, root: nil, tree: {})
    main, extras = entries.partition { |e| !e.extra }
    @root = root
    @tree = tree
    @entries = ordered(root, main) + by_date(extras)
  end

  # How the order came about: :isfdb or :publication.
  def basis = @by_publication ? :publication : :isfdb

  # Entries in Mark's order (`keys`), one that has joined the series since
  # falling in after the book it would otherwise follow.
  def apply(keys)
    return entries if keys.empty?

    placed, joined = entries.partition { |e| keys.include?(e.key) }
    placed = placed.sort_by { |e| keys.index(e.key) }
    joined.each do |e|
      before = entries[0...entries.index(e)].reverse.find { |b| placed.include?(b) }
      placed.insert(before ? placed.index(before) + 1 : 0, e)
    end
    placed
  end

  private

  # `entries`: all those in the series `id` or in one beneath it.
  def ordered(id, entries)
    inside = entries.group_by { |e| branch(id, e.series_id) }
    own = inside.delete(nil) || []
    return by_number(own) if inside.empty?

    numbered, rest = inside.partition { |child, _| @tree.dig(child, "parent_position") }
    if numbered.empty?
      @by_publication = true
      return by_date(entries)
    end

    numbered.sort_by { |child, _| @tree.dig(child, "parent_position") }.flat_map { |child, theirs| ordered(child, theirs) } +
      by_date(own + rest.flat_map(&:last))
  end

  # Which of `id`'s own series a book's series is, or is beneath. nil: `id` itself.
  def branch(id, series_id)
    seen = []
    while series_id && series_id != id && seen.exclude?(series_id)
      seen << series_id
      up = @tree.dig(series_id, "parent_id")
      return series_id if up == id
      series_id = up
    end
    nil
  end

  def by_number(entries) = entries.sort_by { |e| [ e.position || Float::INFINITY, date(e), e.title.to_s.downcase ] }

  def by_date(entries) = entries.sort_by { |e| [ date(e), e.position || Float::INFINITY, e.title.to_s.downcase ] }

  def date(entry) = entry.released.to_s.match?(/\A(1[5-9]|20)\d\d/) ? entry.released : LAST
end
