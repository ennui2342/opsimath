module Periodicals
  # Mark's magazines in the header search and Add a book: "interzone" finds
  # the magazine, "interzone 94", "analog april 1975" or an issue's ISBN the
  # issue, whether he has it or it's a gap.
  #
  # Every word must be part of the magazine's name (or one it went under:
  # Astounding, for Analog), an issue's number or its date, so a book that
  # shares a word with one ("The Astounding-Analog Reader") finds no issue.
  class Search
    MOST = 12

    MONTHS = Date::MONTHNAMES.compact.map(&:downcase).freeze
    SEASONS = %w[spring summer autumn fall winter].freeze
    # In a search beside the name and number, saying nothing themselves.
    FILLER = %w[issue the of and magazine].freeze
    # In magazines' names, and as likely a book's: they don't find one alone.
    COMMON = %w[science fiction fact fantasy stories story sf].freeze

    attr_reader :query, :periodicals, :issues, :more

    def self.run(query) = new(query)

    # An issue of one magazine, by what's typed beside its scanned barcode.
    def self.in(periodical, asked) = new(asked, periodical:)

    # The magazine's name out of a search for one of its issues, to look
    # ISFDB's magazines up by: "analog april 1975" -> "analog".
    def self.name_in(query)
      query.to_s.split.reject { |w| w.match?(/\d/) || date_word?(w.downcase) || w.match?(/\A(?:no|vol|issue)\.?\z/i) }.join(" ")
    end

    def self.date_word?(word) = word.length >= 3 && (MONTHS + SEASONS).any? { |d| d.start_with?(word.delete(".,")) }

    def initialize(query, periodical: nil)
      @query = query.to_s.strip
      @periodicals = []
      found = periodical ? of_one(periodical) : look
      @issues = found.first(MOST)
      @more = found.size - @issues.size
    end

    def any? = periodicals.any? || issues.any?

    # Where a search that found nothing else goes straight to: the magazine,
    # or the one issue if he has it.
    def sole
      return issues.first.work if issues.one? && issues.first.work
      return if issues.any? || @asked

      periodicals.first if periodicals.one?
    end

    private

    def look
      if (barcode = Barcode.key(@query)) then (@periodicals = Barcode.magazines(barcode)) && []
      elsif (isbn = Isbn.normalize(@query)) then with_isbn(isbn)
      else by_name
      end
    end

    def of_one(periodical)
      words = TitleWords.fold(@query).split - FILLER
      words.any? ? issues_of(periodical, words) : []
    end

    # An issue on file under an ISBN ISFDB doesn't have is found by its edition's.
    def with_isbn(isbn)
      both = [ isbn, Isbn.to_13(isbn), Isbn.to_10(isbn) ].compact.uniq
      printed = both.map { |i| PeriodicalIssue.where("printings @> ?", [ { isbn: i } ].to_json) }.reduce(:or)
      held = Edition.joins(:edition_identifiers).where(edition_identifiers: { id_type: %w[isbn13 isbn10], value: both })
      with_card(printed.or(PeriodicalIssue.where(work_id: EditionContent.where(edition_id: held.select(:id)).select(:work_id))))
    end

    # Notes the magazines meant; -> the issues asked for.
    def by_name
      words = TitleWords.fold(@query).split - FILLER
      return [] if words.empty?

      names = PeriodicalIssue.distinct.pluck(:periodical_id, :title).group_by(&:first)
      Periodical.order(:name).flat_map do |periodical|
        known = [ periodical.name, *names[periodical.id]&.map(&:last) ].map { |n| TitleWords.fold(n).split - FILLER }
        rest = known.filter_map { |name| beyond(words, name) }.min_by(&:size) or next []
        @periodicals << periodical
        @asked ||= rest.any?
        rest.any? ? issues_of(periodical, rest) : []
      end
    end

    # The words typed that aren't the name's; nil if it isn't this magazine
    # that's meant: a word left that's no number or date, or only common
    # ones matched.
    def beyond(words, name)
      named, rest = words.partition { |w| !w.match?(/\A\d+\z/) && name.any? { |n| n.start_with?(w) } }
      return if named.empty? || rest.any? { |w| !w.match?(/\A\d+\z/) && !self.class.date_word?(w) }

      rest if (named - COMMON).any? || (name - named).empty?
    end

    def issues_of(periodical, words)
      with_card(periodical.issues).select { |issue| words.all? { |w| says?(issue, w, words) } }
    end

    def says?(issue, word, words)
      return label(issue).any? { |l| l.start_with?(word) } unless word.match?(/\A\d+\z/)
      return true if issue.number.to_s.scan(/\d+/).include?(word)
      return issue.year == word.to_i || label(issue).include?(word) if word.to_i.between?(1800, 2100)

      # A weekly's day of the month: "analog june 22 1981"
      words.any? { |w| !w.match?(/\A\d+\z/) } && label(issue).include?(word)
    end

    def label(issue) = TitleWords.fold(issue.label).split

    def with_card(issues) = issues.in_order.includes(:periodical, work: WorksController::CARD_INCLUDES).to_a
  end
end
