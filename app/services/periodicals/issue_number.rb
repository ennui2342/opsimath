module Periodicals
  # A magazine issue's number, read out of its ISFDB publication's note:
  # ISFDB has no field for it. Forms seen in the mirror (2026-12-28):
  #
  #   #94 …                      Interzone
  #   <li>Issue 12               Shoreline of Infinity, Clarkesworld
  #   Vol. 37, No. 2 (Whole Number 445)   Asimov's
  #   Vol. CXX No. 6             Analog, which has no whole number
  #
  # Only where the note states it, at the start of a line or sentence:
  # "Magazines reviewed: 'Albedo One, #15'" is about another magazine.
  # Nothing found is nil, for the sync's report, never a guess.
  module IssueNumber
    Result = Struct.new(:number, :volume, :volume_number, keyword_init: true)

    # 250, 250/251, 7 & 8, 4-5
    DIGITS = /\d{1,4}(?:\s*(?:[-–\/&+,]|and)\s*\d{1,4}\b)*(?![\d\/]|\.\d)/
    NO = /(?:numbers?|nos?|nums?|issues?)\b\.?/i
    WHOLE = /\bwhole\s+(?:#{NO}\s*)?#?\s*(#{DIGITS})/i
    START = /(?:^|[.;]\s+)[\s•*●]*(?:double\s+issue\b[,:\s]*)?/i
    STATED = /#{START}(?:magazine\s+)?(?:(?:issue\s+)?#{NO}\s*:?\s*#?|#)\s*(#{DIGITS})/i
    VOLUME = /\bvol(?:ume)?s?\b\.?\s*([ivxlcdm]+|\d+)\b[\s,.;:•]*(?:#{NO}\s*#?|#)\s*(#{DIGITS})/i

    TENS = %w[twenty thirty forty fifty sixty seventy eighty ninety].each_with_index.to_h { |w, i| [ w, (i + 2) * 10 ] }.freeze
    UNITS = %w[one two three four five six seven eight nine].each_with_index.to_h { |w, i| [ w, i + 1 ] }.freeze
    SPELLED = /(?<=number )(#{TENS.keys.join("|")})(?:[- ](#{UNITS.keys.join("|")}))?\b/i

    # `title`: ISFDB's early New Worlds have it there ("Volume 1, Number 3").
    def self.read(note, title: nil)
      text = plain(note).gsub(SPELLED) { (TENS.fetch($1.downcase) + UNITS.fetch($2.to_s.downcase, 0)).to_s }
      volume, volume_number = (text.match(VOLUME) || title.to_s.match(VOLUME))&.captures
      whole = text[WHOLE, 1] || (volume ? text.sub(VOLUME, "") : text)[STATED, 1]
      Result.new(number: tidy(whole), volume: volume && arabic(volume), volume_number: tidy(volume_number))
    end

    # The note as text, one line per HTML line or list item.
    def self.plain(note)
      CGI.unescapeHTML(note.to_s.gsub(/<!--.*?-->/m, "").gsub(%r{<(?:br|/?p|/?li|/?ul|/?div)\b[^>]*>}i, "\n").gsub(/<[^>]*>/, ""))
         .gsub(/[ \t\u00a0]+/, " ")
    end

    # "411/412", "7 & 8" -> "411-412", "7-8"
    def self.tidy(digits) = digits&.scan(/\d+/)&.map { |d| d.to_i.to_s }&.then { |n| n.one? ? n.first : "#{n.first}-#{n.last}" }

    ROMAN = { "I" => 1, "V" => 5, "X" => 10, "L" => 50, "C" => 100, "D" => 500, "M" => 1000 }.freeze

    def self.arabic(text)
      return text.to_i.to_s if text.match?(/\A\d+\z/)

      values = text.upcase.chars.map { |c| ROMAN.fetch(c) }
      values.each_with_index.sum { |v, i| v < values[i + 1].to_i ? -v : v }.to_s
    end
  end
end
