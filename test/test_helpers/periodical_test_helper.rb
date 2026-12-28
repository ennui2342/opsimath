# A magazine with its issues, through the real sync.
module PeriodicalTestHelper
  def magazine_pub(id, label, date, note, **more)
    { "id" => id, "title" => "Interzone, #{label}", "date" => date, "type" => "MAGAZINE", "binding" => "A4", "publisher" => "TTA Press", "price" => "£3.95",
      "page_count" => 64, "isbn" => "", "cover_url" => "https://covers.example/#{id}.jpg", "cover_artists" => [ "Jim Burns" ], "note" => note }.merge(more.stringify_keys)
  end

  RUN = [ [ 1, "April 1995", "1995-04", "#94" ], [ 2, "May 1995", "1995-05", "#95" ], [ 3, "January-February 2016", "2016-01", "#262" ] ].freeze

  def interzone(*pubs)
    pubs = RUN.map { |p| magazine_pub(*p) } + [ magazine_pub(4, "May 2024", "2024-05", "#298", binding: "ebook") ] if pubs.empty?
    stub_isfdb("/magazines/25495/issues", { id: 25495, name: "Interzone", publications: pubs })
    Periodical.create!(name: "Interzone", isfdb_series_ids: [ 25495 ]).tap { |p| Periodicals::Sync.run([ p ]) }
  end

  def issue(number) = PeriodicalIssue.find_by!(number: number.to_s)
end
