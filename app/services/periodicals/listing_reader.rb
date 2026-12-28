module Periodicals
  # Which issues of a magazine an eBay listing is selling, read out of its
  # title (docs/MAGAZINES.md, "Bargain hunting"):
  #
  #   INTERZONE No.247 JUL-AUG 2013 SCIENCE FICTION …     #247
  #   Analog Science Fiction Magazine Vol 82 No.1 (September 1968)
  #   Interzone Magazine X5 #165 to 167, 172 & 173 …      a lot of five
  #   91 - January 1995                 an entry on a "pick an issue" menu
  #
  # The number and the date check each other: more than a year apart, it's
  # another magazine's or a slip, and the listing isn't read. Nothing sure is
  # nothing at all, never a guess.
  class ListingReader
    # `lot`: several magazines sold together; `copies`: how many, if it says.
    Result = Struct.new(:issues, :lot, :copies, keyword_init: true)

    # Books and oddments that share a magazine's name.
    NOT_ISSUES = /\b(anthology|(very )?best of|audio ?books?|mp3|cd|dvd|e-?book|kindle|digital|pdf|postcard|poster|magnet|fridge|t-?shirt|art print|collection of art|atari|computing)\b/i
    # Sellers' patter, and codes with numbers of their own.
    NOISE = /\blot\s*\#\s*\d+|£\s*[\d.]+|\bref\W*\w+|\b\d+(st|nd|rd|th)\b|\b\d+\s?%|\b\d+\s?(pages|pp)\b|
             \b(free|fast)?\s*uk\s+(seller|stock|p\s?&\s?p|post\w*|deliver\w*|dispatch|shipping)\b/ix
    REPRINT = /\b(british|uk|u\.k|(australian|canadian|spanish|german|italian)\s+edition)\b/i
    LOT = /\b(job ?lot|lot of|bundle|set of|(?:full|complete) (?:year|(?:19|20)\d\d)|x\s?\d{1,3}|\d{1,3}\s?x|\d{1,3}\s+(?:different\s+)?(?:issues|magazines|mags|copies))\b/i
    COPIES = /\bx\s?(\d{1,3})\b|\b(\d{1,3})\s?x\b|\b(\d{1,3})\s+(?:[a-z&-]+\s+){0,4}(?:issues|magazines|mags|copies)\b/i

    NUM = /\d{1,3}(?![\d½¼]|\.\d)/
    LIST = /#{NUM}(?:\s*(?:,|&|\+|\/|-|–|\band\b|\bto\b)\s*(?:#|no\.?\s)?\s*#{NUM})*/i
    MARKED = /(?:#|\b(?:numbers?|nos?|nums?|issues?|iss)\b\.?)\s*:?\s*(?:no\b\.?\s*)?#?\s*(#{LIST})/i
    VOLUME = /\bvol(?:ume)?\b\.?\s*:?\s*([ivxlcdm][ivxlcdm1]*|\d+)\b[\s,.;:\/-]*(?:(?:#|\bno\b\.?|\bnumber|\bissue)\s*#?\s*(\d{1,2})\b)?/i

    MONTHS = Date::ABBR_MONTHNAMES.compact.map(&:downcase).each_with_index.to_h { |m, i| [ m, i + 1 ] }.freeze
    MONTH = /(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)(?![a-z])/i
    SEASON = /\b(?:spring|summer|autumn|fall|winter)\b/i
    YEAR = /(?:(?:19|20)\d\d|['’]\d\d|\d\d(?!\d))(?!\d)/
    DATE = /\b(#{MONTH}(?:(?:\s*(?:,|&|\+|\/|-|–|\band\b|\bto\b)\s*|\s+)#{MONTH})*|#{SEASON})[\s,.\/-]*(?:\d{1,2}(?:st|nd|rd|th)?\s*,\s*|issue\s+)?(#{YEAR})/i

    def self.fold(text) = TitleWords.fold(text).split

    def initialize(periodical, issues: periodical.issues.to_a)
      @periodical = periodical
      @issues = issues.select(&:paper)
      @by_number = Hash.new { |h, k| h[k] = [] }
      @issues.each { |i| i.number.to_s.scan(/\d+/).each { |n| @by_number[n.to_i] << i } }
      @names = name_words
    end

    # The words that tell each of its names from other magazines':
    # [["analog"], ["astounding"]], [["shoreline", "infinity"]]
    attr_reader :names

    # Enough to search for alone: "interzone". "Analog" isn't, being one of
    # the words of "Analog Science Fiction and Fact".
    def plain?(name) = @issues.none? { |i| (self.class.fold(i.title) & Search::COMMON).any? && (name - self.class.fold(i.title)).empty? }

    # A listing's `title`; for a menu's entry (`choice`) or a lot, the words
    # that say which: "91 - January 1995", the description. -> Result, or nil
    # if it isn't this magazine or doesn't say.
    def read(title, choice: nil, detail: nil)
      return if title.match?(NOT_ISSUES) || !named?([ title, choice ].join(" "))
      return if american? && clean([ title, choice ].join(" ")).match?(REPRINT)
      return choice(choice) if choice

      text = clean(title)
      # A volume's number first: "Vol X111" isn't a hundred and eleven copies.
      return lot(text, clean(detail.to_s)) if text.gsub(VOLUME, " ").match?(LOT)

      issue = one(text)
      return Result.new(issues: [ issue ], lot: false, copies: 1) if issue && !several?(text)

      together(text)
    end

    def named?(text)
      words = self.class.fold(text)
      @names.any? { |name| (name - words).empty? }
    end

    # Priced in dollars: its British printing is another magazine, whose
    # dates run months behind.
    def american?
      @american ||= begin
        prices = @issues.flat_map(&:printings).filter_map { |p| p["price"].presence }
        prices.count { |p| p.include?("$") } > prices.size / 2 ? :yes : :no
      end
      @american == :yes
    end

    private

    # A run's titles by the first word of each: "Astounding Stories of
    # Super-Science" and "Astounding Science-Fiction" are both Astounding.
    def name_words
      titles = @issues.map(&:title).tally.select { |_, n| n > 1 }.keys.presence || [ @periodical.name ]
      own = titles.map { |t| self.class.fold(t) - Search::FILLER }.reject(&:empty?)
      own.group_by { |words| (words - Search::COMMON).first || words.first }.values.map do |alike|
        shared = alike.reduce(:&)
        (shared - Search::COMMON).presence || shared
      end
    end

    # "Date 05/1957" as "May 1957"
    def clean(text)
      text.gsub(NOISE, " ").gsub(/(?<![\d\/])(0?[1-9]|1[0-2])\/((?:19|20)\d\d)\b/) { "#{Date::MONTHNAMES[$1.to_i]} #{$2}" }.squish
    end

    # Two numbers of two issues: "292/293" is one, a double; and ISFDB can
    # have a number on two (Shoreline's 38), which one listing isn't both of.
    def several?(text) = numbers(text).then { |ns| ns.size > 1 && of_numbers(ns).size > 1 }

    # "#214 & #217", "September - December 1966": a lot that isn't called one.
    # Not "March 1981", a month with two issues: it doesn't say which.
    def together(text)
      return unless several?(text) || text.scan(DATE).flat_map { |said, _| months_in(said) }.uniq.size > 1

      found = lot(text, "")
      found if found.issues.size > 1
    end

    # An entry on a menu. One naming another magazine ("Black Static 45") has
    # words left over, so there the number and the date have to agree.
    def choice(text)
      text = clean(text)
      issue = one(text, bare: text[/\A[a-z\s\/&]*(#{NUM})/i, 1]&.to_i) unless several?(text)
      return if others?(text) && !(issue && @agreed) && !named?(text)

      issue ? Result.new(issues: [ issue ], lot: false, copies: 1) : together(text)
    end

    def others?(text)
      words = self.class.fold(text.gsub(/#{MONTH}|#{SEASON}/i, " ")).reject { |w| w.match?(/\d/) || w.size < 4 }
      (words - Search::FILLER - Search::COMMON - @names.flatten - @issues.flat_map { |i| self.class.fold(i.title) }.uniq - %w[double special volume edition]).any?
    end

    # The one issue a text is about.
    def one(text, bare: nil)
      @agreed = false
      number = numbers(text).first || bare
      dated = on_date(text)
      if number && (found = @by_number[number]).any?
        both = found & dated
        @agreed = both.any?
        return both.first if both.one?

        year = date_in(text)&.last || text[/\b(?:19|20)\d\d\b/]&.to_i
        found = found.select { |i| i.year.nil? || (i.year - year).abs <= 1 } if year
        return (found.first if found.one?)
      end
      volume, in_volume = text.match(VOLUME)&.captures
      volume &&= IssueNumber.arabic(volume.match?(/[a-z]/i) ? volume.tr("1", "i") : volume)
      return (dated.first unless british?(dated.first, volume)) if dated.one?

      wanted = in_volume && [ volume, in_volume.to_i.to_s ]
      (dated.presence || @issues).select { |i| wanted == [ i.volume, i.volume_number ] }.then { |f| f.first if f.one? }
    end

    # Astounding's British printing began its volumes again: December 1955
    # is Vol. XI there, LVI in America. It often doesn't say it's British.
    def british?(issue, volume)
      american? && volume && issue.volume && issue.year.to_i.between?(1939, 1963) && volume.to_i <= 20 && issue.volume.to_i > volume.to_i + 3
    end

    # Several at once. What's found must come to the number of copies, when
    # it's stated: numbers, then a whole year ("Complete 1966 Run (12
    # Issues)"), then dates. Else it's a lot that doesn't say which.
    def lot(text, detail)
      copies = [ text, detail ].filter_map { |t| t.gsub(VOLUME, " ").match(COPIES)&.captures&.compact&.first&.to_i }.first
      ways = [ text, detail ].compact_blank.flat_map do |t|
        [ of_numbers(numbers(t)), all_dated(t), whole_year(t, copies), *([ of_numbers(free_numbers(t)), year_first(t) ] if copies) ]
      end.compact.select { |issues| issues.size > 1 && in_year?(issues, text) }
      issues = (copies ? ways.find { |w| w.size == copies } : ways.first) || []
      Result.new(issues:, lot: true, copies: copies || issues.size.nonzero?)
    end

    def of_numbers(numbers) = numbers.flat_map { |n| @by_number[n] }.uniq

    def in_year?(issues, text)
      year = text[/\b(?:19|20)\d\d\b/]&.to_i
      year.nil? || issues.any? { |i| i.year.nil? || (i.year - year).abs <= 1 }
    end

    def whole_year(text, copies)
      years = text.scan(/\b(?:19|20)\d\d\b/).uniq
      return unless years.one?

      issues = @issues.select { |i| i.year == years.first.to_i }
      issues if text.match?(/\b(complete|full|all)\b/i) || issues.size == copies
    end

    # "#165 to 167, 172 & 173" -> [165, 166, 167, 172, 173]. The name is
    # as good as a "#": "Interzone 256", "Shoreline of Infinity 36:".
    def numbers(text)
      text = text.gsub(VOLUME, " ")
      lists = text.scan(MARKED).flatten
      lists = text.scan(after_name).flatten if lists.empty?
      lists.flat_map { |list| expand(list) }.uniq
    end

    def after_name
      @after_name ||= begin
        named = @names.map { |words| words.map { |w| Regexp.escape(w) }.join('\W+(?:of\W+){0,1}') }.join("|")
        /\b(?:#{named})\W+(?:magazine\W+)?(#{LIST})/i
      end
    end

    def expand(list)
      list.scan(/(to\b|-|–)?\s*(?:#|no\.?\s)?\s*(\d+)/i).each_with_object([]) do |(range, n), out|
        n = n.to_i
        from = out.last
        range && from && n > from && n - from < 100 ? out.concat((from + 1..n).to_a) : out << n
      end
    end

    # "Nos. APRIL 188, MAY/JUNE 189", "(63 64 65 66 75 87 91)"
    def free_numbers(text)
      text.gsub(VOLUME, " ").gsub(COPIES, " ").scan(/(?<![\d.£'’])\b#{NUM}\b/).map(&:to_i).select { |n| @by_number.key?(n) }.uniq
    end

    # -> [months or a season, year], as written
    def date_in(text)
      if (found = text.match(DATE))
        return [ found[1], year_of(found[2]) ]
      end
      # "Astounding July British Edition … 1945"
      months, years = text.scan(/\b#{MONTH}/).uniq, text.scan(/\b(?:19|20)\d\d\b/).uniq
      [ months.first, years.first.to_i ] if months.one? && years.one?
    end

    def year_of(text)
      return text.to_i if text.size == 4

      two = text[/\d\d/].to_i
      two > 29 ? 1900 + two : 2000 + two
    end

    # The issues of the date a text gives.
    def on_date(text)
      said, year = date_in(text)
      return [] unless said

      found = dated(said, year)
      return found if found.size < 2

      # A month with two issues: "mid September 1982"; a weekly's day.
      mid = text.match?(/\bmid\b/i)
      found = found.select { |i| i.label.to_s.match?(/\bmid\b/i) == mid }
      day = text[/#{MONTH}\s+(\d{1,2})(?:st|nd|rd|th)?\s*,/i, 1]
      day ? found.select { |i| i.label.to_s.match?(/\b#{day}\b/) } : found
    end

    # Every month of every date given: a lot's.
    def all_dated(text) = text.scan(DATE).flat_map { |said, year| dated(said, year_of(year), range: true) }.uniq

    # "1977 Feb Mar Apr", "1991 Run (Jan-Aug"
    def year_first(text)
      text.scan(/\b((?:19|20)\d\d)\b[^\d]{0,12}?\b(#{MONTH}(?:[\s,&\/–-]+#{MONTH})*)/i).flat_map { |year, said| dated(said, year.to_i, range: true) }.uniq
    end

    def dated(said, year, range: false)
      season = said[SEASON]&.downcase
      months = months_in(said, range:)
      @issues.select do |issue|
        next unless issue.year == year || issue.label.to_s.include?(year.to_s)

        season ? TitleWords.fold(issue.label).include?(season) : (months_of(issue) & months).any?
      end
    end

    def months_of(issue)
      (@months ||= {})[issue.id || issue] ||= months_in(issue.label.to_s).presence || [ issue.date.to_s[/\A\d{4}-(\d\d)/, 1].to_i ]
    end

    def months_in(text, range: false)
      months = text.scan(/\b#{MONTH}/i).map { |m| MONTHS.fetch(m[0, 3].downcase) }
      return months unless range && months.size == 2 && text.match?(/-|–|\bto\b/i) && months.first < months.last

      (months.first..months.last).to_a
    end
  end
end
