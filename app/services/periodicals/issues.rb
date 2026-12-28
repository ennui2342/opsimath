module Periodicals
  # A magazine's ISFDB publications gathered into issues: ISFDB files each
  # printing by itself, so an issue sold on paper and as an ebook is two.
  #
  # Printings with the same date as printed ("Summer 2025") are one issue,
  # and so are printings with the same number. Neither when they're more
  # than half a year apart: one of the notes has it wrong (Asimov's, March
  # 1985 says 189 for 89), and joining them would lose an issue.
  class Issues
    Issue = Struct.new(:number, :volume, :volume_number, :label, :title, :date, :printings, keyword_init: true)
    Printing = Struct.new(:publication, :number, :label, :title, keyword_init: true)

    APART = 6 # months

    # A volume's numbers starting again is the usual thing (Analog, 1-13).
    # New Worlds' ran on: "Vol 36, No 107" is its 107th issue.
    RUNS_ON = 0.8

    def self.group(publications) = new(publications).group

    def initialize(publications)
      @publications = publications
    end

    # -> [Issue], oldest first, the undated last
    def group
      by_label = printings.group_by { |p| p.label ? p.label.downcase : p.publication["id"] }.values.flat_map { |same| apart(same) }
      numbered, rest = by_label.partition { |same| number_of(same) }
      by_number = numbered.group_by { |same| number_of(same) }.values.flat_map { |groups| apart(groups.flatten) }
      (by_number + rest).map { |same| issue(same) }
                        .sort_by { |i| [ i.date.present? ? 0 : 1, i.date.to_s, i.number.to_i ] }
    end

    # "Interzone, January-February 2013" -> ["Interzone", "January-February 2013"].
    # A weekly's has a comma of its own: "Analog ..., June 22, 1981". A name
    # with no date after it has no label.
    def self.split_title(title)
      title = CGI.unescapeHTML(title.to_s)
      name, label = title.match(/\A(.+?),\s*(vol(?:ume)?\b.*\d.*|[^,]*\d{1,2}, *\d{4}|[^,]*\d[^,]*)\z/i)&.captures
      name ? [ name, label ] : [ title, nil ]
    end

    private

    def printings
      read = @publications.map { |p| [ p, IssueNumber.read(p["note"], title: p["title"]) ] }
      whole_numbers!(read.map(&:last))
      read.map do |publication, number|
        title, label = self.class.split_title(publication["title"])
        Printing.new(publication:, number:, title:, label:)
      end
    end

    def whole_numbers!(numbers)
      in_volumes = numbers.select { |n| n.volume_number && n.number.nil? }
      return if in_volumes.size < 10 || in_volumes.map(&:volume_number).uniq.size < in_volumes.size * RUNS_ON

      in_volumes.each { |n| n.number = n.volume_number }
    end

    def apart(printings)
      printings.sort_by { |p| date(p) }.slice_when { |a, b| date(a) != "" && date(b) != "" && months(b) - months(a) > APART }.to_a
    end

    def date(printing) = printing.publication["date"].to_s

    def months(printing)
      year, month = date(printing).split("-").map(&:to_i)
      year * 12 + (month || 1)
    end

    # The paper copy first: an ebook can come out months later, and an issue
    # goes by its paper copy's name, date and number.
    def in_order(printings)
      printings.sort_by { |p| [ PeriodicalIssue.print?(p.publication["binding"]) ? 0 : 1, date(p).presence || "9999", p.publication["id"] ] }
    end

    def number_of(printings) = in_order(printings).filter_map { |p| p.number.number }.first

    def issue(printings)
      printings = in_order(printings)
      first = printings.first
      volumes = printings.map(&:number).find(&:volume)
      Issue.new(number: number_of(printings), volume: volumes&.volume, volume_number: volumes&.volume_number, label: first.label,
                title: first.title, date: date(first).presence, printings: printings.map(&:publication))
    end
  end
end
