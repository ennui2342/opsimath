# What Mark collects, as a rule over a wishlist book's ISFDB printings
# (docs/BARGAIN_HUNTING.md, "What counts as wanted"). A single row.
#
# Format first, then cover art: Mark collects paperbacks for their covers
# and artists, not for being early printings, so any year will do.
#
# - A want with printing_override_ids wants exactly those printings.
# - A book with an A-format printing wants all its A-formats.
# - A book with no A-format, if it's recent (first published within
#   recent_years) or — with buy_new_for_living_authors on — its author is
#   alive, is *buy new* — not hunted, so the author is paid.
#   buy_new_override forces this either way.
# - Otherwise (an older book by a dead author, never in A-format) it
#   wants its B-formats (ISFDB `tp`), or any physical printing if it was
#   never paperbacked at all.
# - A book ISFDB has no printings for is hunted unless its author is
#   alive or unknown — then it's buy new — with every listing's printing
#   unknown.
# - Book club editions are never wanted, while exclude_book_clubs is on.
#
# An author ISFDB can't identify counts as living: the default leans
# towards paying the author.
class CollectingProfile < ApplicationRecord
  Verdict = Struct.new(:rule, :wanted, :first_year, keyword_init: true) do
    def wanted?(printing) = wanted.include?(printing)

    def hunt? = rule != :buy_new
  end

  def self.current = first || create!

  validates :recent_years, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :favourite_artist_min_owned, numericality: { only_integer: true, greater_than_or_equal_to: 1 }

  # `ignore_override:` gives the rule's own answer — the candidates the
  # cover picker offers, whatever Mark has chosen among them.
  def verdict(want, printings = want.printings, ignore_override: false)
    first_year = printings.filter_map(&:year).min
    verdict = ->(rule, wanted = []) { Verdict.new(rule:, wanted:, first_year:) }

    if want.printing_override_ids && !ignore_override
      return verdict.(:override, printings.select { |p| want.printing_override_ids.include?(p.isfdb_pub_id) })
    end

    eligible = exclude_book_clubs ? printings.reject(&:book_club?) : printings
    a_formats = eligible.select(&:a_format?)
    return verdict.(:a_format, a_formats) if a_formats.any?
    return verdict.(:buy_new) if buy_new?(want, first_year)
    return verdict.(:unknown_printings) if printings.empty?

    b_formats = eligible.select(&:b_format?)
    b_formats.any? ? verdict.(:b_format, b_formats) : verdict.(:no_paperback, eligible)
  end

  # The printings a book's covers are offered from — the bargain-hunting
  # cover picker and the artist page show the same set: the rule's
  # candidates by default (every setting applied), or with `all_formats:`
  # every physical printing, settings aside — book clubs included.
  # `want` may be unsaved (Want.new(work:)) for a book not on the wishlist.
  def offered_printings(want, all_formats: false, printings: want.printings)
    return printings if all_formats

    verdict(want, printings, ignore_override: true).wanted
  end

  # Artists on at least favourite_artist_min_owned of Mark's owned
  # editions, plus the always list, minus the never list. Worked out from
  # the collection on every call, so it keeps up as books are catalogued
  # (and their cover artists filled in by ISFDB enrichment) with nothing
  # to maintain but the two exception lists.
  # Memoized per instance: a page or report shares one profile.
  def favourite_artists
    @favourite_artists ||=
      (owned_artist_counts.select { |_, n| n >= favourite_artist_min_owned }.keys | favourite_artists_always) -
      favourite_artists_never
  end

  # The star on an artist's page: a favourite or not, whatever the
  # owned-covers rule says — onto the always list (off never) or the
  # never list (off always).
  def favourite!(artist, on:)
    always = favourite_artists_always - [ artist ]
    never = favourite_artists_never - [ artist ]
    on ? always << artist : never << artist
    update!(favourite_artists_always: always, favourite_artists_never: never)
    @favourite_artists = nil
  end

  # {artist => number of Mark's owned editions with their cover}, most first.
  # Not magazines: a run of Interzone doesn't make its artists favourites.
  def owned_artist_counts
    @owned_artist_counts ||= begin
      owned = Copy.where(disposition: "owned").select(:edition_id)
      magazines = EditionContent.where(work_id: PeriodicalIssue.select(:work_id)).select(:edition_id)
      Edition.where(id: owned).where.not(id: magazines).where.not(cover_artist: [ nil, "" ])
             .pluck(:cover_artist).flat_map { |a| a.split(", ") }.tally
             .sort_by { |artist, n| [ -n, artist ] }.to_h
    end
  end

  # An unknown year isn't recent — the author's status decides those.
  def recent?(year) = year.present? && year >= Date.current.year - recent_years

  private

  def buy_new?(want, first_year)
    return want.buy_new_override unless want.buy_new_override.nil?

    recent?(first_year) || (buy_new_for_living_authors && want.author_status != :dead)
  end
end
