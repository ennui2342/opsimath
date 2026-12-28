module Periodicals
  # A magazine's barcode says which magazine it is, never which issue
  # (Mark's Interzones, 2026-12-28), so it's kept by the part every issue
  # shares:
  #
  #   9770264359220   977, the ISSN less its check digit, two digits that
  #                   change with the price, a check digit -> "9770264359"
  #   071486023418    a US magazine's retail UPC, the same each issue
  #
  # The ISSN's comes from ISFDB's notes (Sync). A UPC can't be known
  # beforehand: Mark says which magazine it is once, and it's remembered.
  # pocket.js's barcodeKey is this one's twin.
  module Barcode
    # A misprint, or another magazine's ISSN mentioned, is in a note or two.
    STATED = 3

    # What's scanned or typed, as kept; nil if it's no magazine's: an ISBN,
    # or a UPC with the five-digit add-on of a US paperback (UpcLookup).
    def self.key(text)
      digits = text.to_s.strip.sub(/\s*\+?\s+\d{2}\z/, "").delete("- ")
      return digits[0, 10] if digits.match?(/\A977\d{10}\z/)

      digits[/\A0?(\d{12})\z/, 1]
    end

    def self.magazines(key) = Periodical.where("barcodes @> ARRAY[?]::varchar[]", key).order(:name).to_a

    def self.learn(periodical, key) = periodical.update!(barcodes: periodical.barcodes | [ key ])

    # -> the keys of the ISSNs ISFDB's notes give a magazine
    def self.in_notes(publications)
      publications.flat_map { |p| IssueNumber.plain(p["note"]).scan(/ISSN\D{0,12}(\d{4})\s?-?\s?(\d{3})([\dX])/i).uniq }
                  .select { |a, b, check| check.upcase == check_digit(a + b) }
                  .map { |a, b, _| "977#{a}#{b}" }.tally.select { |_, n| n >= STATED }.keys
    end

    def self.check_digit(seven)
      left = -seven.chars.each_with_index.sum { |d, i| d.to_i * (8 - i) } % 11
      left == 10 ? "X" : left.to_s
    end
  end
end
