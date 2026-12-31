# When a book is out, from the dates providers give ("2027-02-16", "2027-02",
# "2027"; ISFDB's 0000 is unknown, its 8888 and 9999 no date yet).
module ReleaseDate
  FORMAT = /\A\d{4}(-\d{2}){0,2}\z/

  # The date a book is first out, when that's still to come; nil when any of
  # its editions is out, or nothing is known. `first_year` is the book's own:
  # The Beginning Place (1980) reissued next year isn't a forthcoming book.
  def self.ahead(dates, first_year: nil, today: Date.current)
    return if first_year && first_year < today.year

    dates = dates.map { |d| d.to_s.gsub("-00", "") }.select { |d| d.match?(FORMAT) && d.between?("0001", "8000") }
    first = dates.min or return
    first = dates.select { |d| d.start_with?(first) && d != first }.min || first # "2027-06" and "2027-06-10": the day is known
    first if first > today.iso8601
  end

  # "16 Feb 2027", "Feb 2027", "2027"
  def self.label(date)
    year, month, day = date.to_s.split("-").map(&:to_i)
    return date.to_s unless month

    Date.new(year, month, day || 1).strftime(day ? "%-d %b %Y" : "%b %Y")
  rescue Date::Error
    date.to_s
  end
end
