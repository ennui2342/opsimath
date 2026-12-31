class Work < ApplicationRecord
  has_paper_trail

  enum :literary_form, {
    novel: "novel",
    novella: "novella",
    short_story: "short_story",
    collection: "collection",
    anthology: "anthology",
    nonfiction: "nonfiction",
    essay: "essay",
    # ISFDB's OMNIBUS: several novels collected in one book.
    omnibus: "omnibus",
    # A standalone magazine/periodical issue — a genuinely different
    # structural type from anthology (MARC/ONIX both distinguish serial/
    # continuing resources from monographs), not a novel or an edited
    # one-off collection. See docs/INTEGRATIONS.md's Phase 2 addendum.
    periodical: "periodical"
  }

  # The magazine issue this is, if it is one (docs/MAGAZINES.md).
  has_one :periodical_issue, dependent: :nullify

  # Not a magazine's issue. What takes a work's title, links, authors or
  # series from its ISFDB title record works on these: an issue's record is
  # a year of its editor's work ("Interzone - 1985"), shared by the others.
  scope :books, -> { where.not(id: PeriodicalIssue.where.not(work_id: nil).select(:work_id)) }

  has_many :work_alternate_titles, dependent: :destroy
  has_many :work_identifiers, dependent: :destroy
  # The editions providers know for this work — candidates, not the
  # catalogue's own `editions` (docs/CATALOG.md, "Architecture review").
  has_many :provider_editions, dependent: :destroy
  has_many :provider_edition_refreshes, dependent: :destroy
  # Wanted (docs/CATALOG.md): bargain hunting's book, its eBay listings.
  has_one :want, dependent: :destroy
  has_many :ebay_listings, dependent: :destroy
  has_many :work_contributors, dependent: :destroy
  has_many :contributors, through: :work_contributors
  has_many :work_series, dependent: :destroy
  has_many :series, through: :work_series
  has_many :work_genres, dependent: :destroy
  has_many :genres, through: :work_genres
  has_many :work_subjects, dependent: :destroy
  has_many :subjects, through: :work_subjects
  has_many :work_tags, dependent: :destroy
  has_many :tags, through: :work_tags
  has_many :work_awards, dependent: :destroy
  has_many :awards, through: :work_awards
  has_many :edition_contents, dependent: :destroy
  has_many :editions, through: :edition_contents
  has_many :readings, dependent: :restrict_with_error
  # The book's rating and, if written, review — one per book, whatever
  # readings there have been (docs/DATA_MODEL.md, "Review").
  has_one :review, dependent: :restrict_with_error
  has_many :enrichment_records, as: :entity, dependent: :destroy

  validates :title, presence: true

  # When it's first out, if it isn't yet ("2027-02-16"), by any provider.
  def out_on = ReleaseDate.ahead(provider_editions.map(&:publish_date), first_year: original_publication_year)

  # The work's authors in credit order (role "author"), as the shop app's
  # snapshot lists them.
  def authors
    work_contributors.select { |wc| wc.role == "author" }
                     .sort_by { |wc| wc.display_order || Float::INFINITY }
                     .map(&:contributor)
  end

  # Where the book stands for Mark, for the Books list and the book page:
  # any of :owned, :wanted, :reading, :read, :dnf.
  # The book's editions as the book page lists them: the ones Mark owns
  # first, then the rest, each newest to the catalogue first — so what's
  # on his shelf now leads.
  def editions_in_order
    editions.sort_by { |e| [ EditionHolding.status(e) == "owned" ? 0 : 1, -e.created_at.to_f, -e.id ] }
  end

  def statuses
    list = []
    list << :owned if editions.any? { |e| e.copies.any?(&:owned?) }
    list << :wanted if want
    list << :reading if readings.any?(&:open?)
    list << :read if readings.any?(&:completed?)
    list << :dnf if readings.any?(&:dnf?) && readings.none?(&:completed?)
    list
  end

  # The book's own ISFDB printings — not an omnibus's or collection's that
  # contains it: those whose own title (provider_work_id) is one of the
  # book's ISFDB titles. A printing stored before its title was kept
  # (until the 2026-11-14 refetch reaches it) is judged by its title — and
  # so are they all when none is of a linked title: a wanted book is linked
  # to ISFDB's main title, but one published under a pen name has every
  # printing on a variant of it (The Quiet War: linked to Paul J. McAuley's,
  # printed as by Paul McAuley, 2026-12-25).
  def own_isfdb_printings
    titles = work_identifiers.select { |i| i.id_type == "isfdb_title" }.map(&:value)
    key = WorkMatcher.key(WorkMatcher.short(title))
    printings = provider_editions.select { |p| p.provider == "isfdb" }
    same_title = ->(p) { WorkMatcher.key(WorkMatcher.short(p.title.to_s)) == key }
    own = printings.select { |p| p.provider_work_id ? titles.include?(p.provider_work_id) : same_title.(p) }
    own.presence || printings.select(&same_title)
  end

  # The other titles search finds the book by (CatalogueSearch) — those it
  # had before a rename and ISFDB's variants — for the book page to show,
  # so a match on one explains itself (Evening's Empires, found by "quiet
  # war", 2026-12-25). Not one that's the title again in other case or
  # punctuation.
  def other_titles
    (work_alternate_titles.map(&:title) + isfdb_variant_titles)
      .uniq { |t| TitleWords.fold(t) }.reject { |t| TitleWords.fold(t) == TitleWords.fold(title) }
  end
end
