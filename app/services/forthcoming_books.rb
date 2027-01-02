# Books by the authors in the catalogue that aren't out yet, from the
# providers that can list an author's newest (:newest_by), for the morning
# digest's "New books by your authors" beside ISFDB's (NewReleases), which is
# told of few before publication (docs/CATALOG.md, "Google Books", step 4).
#
# Each living author is asked about once a week, a seventh of them a night:
# which night goes by their id, so there's nothing to keep, and one missed
# waits a week, when books are announced months ahead.
#
# News is a book, in English, credited to that author by their whole name (a
# search for Robert Reed brings Bruce Robert Coffin), that no provider knows
# to have been out before (Empty Space, 2012, is reissued in May 2027), and
# that isn't in the catalogue or announced already, by whatever provider.
class ForthcomingBooks
  NIGHTS = 7
  DEADLINE = 6.minutes # the digest is ten minutes after the job
  ALL_FAILED = 10 # every one of this many failing is the provider's fault, and an alert

  def self.run(**) = new(**).run

  def initialize(today: Date.current, providers: Providers.with(:newest_by), knowing: Providers.with(:search_works))
    @today = today
    @providers = providers
    @knowing = knowing
  end

  # -> number of books recorded. A provider that failed throughout is raised
  # at the end, once the others have been asked.
  def run
    errors = []
    count = @providers.sum do |provider|
      ask(provider)
    rescue StandardError => e
      errors << e
      0
    end
    raise errors.first if errors.any?

    count
  end

  def tonights_authors = authors.select { |a| a.id % NIGHTS == @today.jd % NIGHTS }

  def authors
    Contributor.joins(:work_contributors).where(work_contributors: { role: "author" }).distinct.order(:id).reject do |a|
      (died = a.died_date.to_s[/\A\d{4}/]) && died.to_i < @today.year - NewReleases::OLD ||
        NewReleases::PLACEHOLDERS.include?(a.name.downcase)
    end
  end

  # Those of an author's latest works that are news, soonest first.
  def news(author, works)
    works.select { |w| by?(author, w) && !namesake?(author, w, works) && WorkMatcher.english?(w) && out_on(w) }
         .uniq { |w| WorkMatcher.key(WorkMatcher.short(w.title)) }
         .reject { |w| NewReleases.known?(w.title, w.authors) }
         .select { |w| new_book?(w, author) }.sort_by { |w| out_on(w) }
  end

  private

  def ask(provider)
    started = Time.current
    failed = asked = count = 0
    last_error = nil
    tonights_authors.each do |author|
      break Rails.logger.warn("forthcoming books (#{provider.name}): out of time after #{asked} authors") if Time.current - started > DEADLINE

      asked += 1
      count += news(author, provider.newest_by(author.name)).each { |w| record(w, author, provider) }.size
    rescue Providers::AllowanceSpent => e
      Rails.logger.warn("forthcoming books (#{provider.name}): #{e.message}; stopping after #{asked - 1} authors")
      raise if asked == 1

      break
    rescue StandardError => e
      failed += 1
      last_error = e
      Rails.logger.warn("forthcoming books (#{provider.name}): #{author.name} — #{e.class}: #{e.message}")
    end
    raise last_error if failed == asked && failed >= ALL_FAILED

    Rails.logger.info("forthcoming books (#{provider.name}): #{asked} authors asked, #{failed} failed, #{count} new")
    count
  end

  # The whole name, but for a middle one: "Ursula Le Guin" is Ursula K.
  def by?(author, work)
    mine = WorkMatcher.fold(author.name).split
    exactly?(author, work) || work.authors.any? do |name|
      theirs = WorkMatcher.fold(name).split
      theirs.size > 1 && mine.size > 1 && [ theirs.first, theirs.last ] == [ mine.first, mine.last ]
    end
  end

  def exactly?(author, work)
    mine = WorkMatcher.fold(author.name).split.sort
    work.authors.any? { |name| WorkMatcher.fold(name).split.sort == mine }
  end

  # Credited with a middle name the catalogue's author hasn't, when the same
  # answer has books by exactly the catalogue's name: "Stephen A. King", of
  # Agribusiness and Entrepreneurship, beside Stephen King's (2027-01-02).
  # With none by that name, it's how the provider writes them.
  def namesake?(author, work, works)
    return false if exactly?(author, work) || works.none? { |w| exactly?(author, w) }

    mine = WorkMatcher.fold(author.name).split
    work.authors.none? { |name| (theirs = WorkMatcher.fold(name).split) && (theirs - mine).empty? && [ theirs.first, theirs.last ] == [ mine.first, mine.last ] }
  end

  def out_on(work, others = [])
    all = [ work, *others ]
    ReleaseDate.ahead(all.flat_map { |w| Array(w.editions).map(&:publish_date) }, first_year: all.filter_map(&:first_year).min, today: @today)
  end

  # Not out before, by any provider. When one doesn't answer there's no
  # telling, so it's left for next week.
  def new_book?(work, author)
    missed = []
    found = Providers.search_works(title: WorkMatcher.short(work.title), author: author.name, providers: @knowing, missed:)
    return false if missed.any?

    title = WorkMatcher.key(WorkMatcher.short(work.title))
    out_on(work, found.select { |w| WorkMatcher.key(WorkMatcher.short(w.title)) == title && by?(author, w) }).present?
  end

  # Linked to Add a book's search for it, where it can be wanted.
  def record(work, author, provider)
    date = out_on(work)
    url = "#{Rails.application.config.x.public_url}/add?#{{ q: "#{work.title} #{author.name}" }.to_query}"
    CatalogueEvent.record(kind: NewReleases::KIND, origin: "new_releases",
                          summary: "[#{work.title}](#{url}) by #{author.name} — out #{ReleaseDate.label(date)} · #{Providers.label(provider.name)}",
                          details: { "title" => work.title, "authors" => [ author.name, *work.authors ].uniq, "date" => date, "provider" => provider.name })
  end
end
