# Which of a provider's works is our book, by title and author — one rule
# for every provider (docs/CATALOG.md, "Anchored editions" → "Book-level
# links"). A provider only says how to search (Providers::*#search_works);
# what counts as a match lives here.
#
# A provider often holds several records under one title and author:
# translations that kept the title (ISFDB's German and Dutch "Lexicon"),
# adaptations ("Kindred: A Graphic Novel Adaptation"), one book credited
# two ways (Brian / Brian M. Stableford's "The Paradise Game"). So: records
# with no English printing are dropped, an exact full-title match is
# preferred, and identical English records are taken together, those the
# author leads before those where he's named second: a play of his book is
# under its adapter ("Bill Whitefield, Ray Bradbury", 2026-12-31). Anything
# still ambiguous ("The Past Through Tomorrow: Vol. 2" against "Vol. 1"
# and "Book One") takes nothing — never a guess.
module WorkMatcher
  ENGLISH = [ "eng", "en", "english" ].freeze

  # -> the matching works (several only when they're the same book), or []
  def self.match(works, title:, author: nil)
    surname = surname(author)
    candidates = Array(works).select do |w|
      key(short(w.title)) == key(short(title)) &&
        (surname.nil? || Array(w.authors).any? { |a| surname(a) == surname }) &&
        english?(w)
    end
    exact = candidates.select { |w| [ key(title), key(plain(title)) ].include?(key(w.title)) }
    return exact.select { |w| surname(Array(w.authors).first) == surname }.presence || exact if exact.any?

    candidates.size == 1 ? candidates : []
  end

  # Whether two titles can be the same book's: alike up to the colon, and not
  # each with something different after it. Open Library files "Luna: Moon
  # Rising" under "Luna: Wolf Moon", and passed its ISBN on (2026-12-31).
  def self.same_volume?(one, other)
    return false unless key(short(one)) == key(short(other))

    one, other = volume(one), volume(other)
    one.empty? || other.empty? || one == other
  end

  # What follows the colon: the book, where a series is named before it
  # ("Luna: Wolf Moon"), or a subtitle.
  def self.volume(title) = key(plain(title).split(":", 2)[1])

  # No language known counts as English: most records don't say.
  def self.english?(work)
    langs = Array(work.languages).map { |l| l.to_s.downcase }.reject(&:blank?)
    langs.empty? || langs.intersect?(ENGLISH)
  end

  def self.english_language?(language) = language.blank? || ENGLISH.include?(language.to_s.downcase)

  SUFFIXES = %w[jr sr ii iii iv].freeze

  # "Kurt Vonnegut, Jr." -> "vonnegut"; "Ursula K. Le Guin" -> "guin".
  def self.surname(name) = (fold(name).split - SUFFIXES).last

  # A title for comparison: folded by the shared rule (TitleWords), without
  # a leading article ("The Futurological Congress" is Lem's
  # "Futurological Congress"; "The Year's Best Science Fiction 2" is "No. 2").
  def self.key(title) = TitleWords.fold(title).sub(/\A(the|a|an) /, "")

  def self.short(text) = text.to_s.split(/[:(]/).first.to_s

  # The title without a bracketed note on the end — Goodreads' series or
  # imprint ("The Syndic (Sphere science fiction)"): what to search a
  # provider for, and what an exact match means. Searching with the note
  # timed ISFDB out on its common words (2026-11-10).
  def self.plain(text) = text.to_s.sub(/\s*\([^()]*\)\s*\z/, "").presence || text.to_s

  def self.fold(text) = I18n.transliterate(text.to_s.tr("’‘", "''")).downcase.delete("'").gsub(/[^a-z0-9]+/, " ").strip
end
