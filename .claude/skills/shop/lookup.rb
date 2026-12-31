# What opsimath and ISFDB know of the books on a shop's shelf, for the /shop
# skill. Sent to the worker pod by ./lookup, so it runs as it is here, not as
# deployed; reads only. ENV["BOOKS"] is base64 of a line a book:
# "Title | Author | Publisher | ISBN digits", the last two if they can be read.
File.write("/proc/self/oom_score_adj", "1000") rescue nil # if memory's short, this goes and not the app
$stdout.sync = true

Shelf = Struct.new(:title, :author, :publisher, :isbn) do
  def key = @key ||= WorkMatcher.key(WorkMatcher.short(title))
  def surname = @surname ||= WorkMatcher.surname(author)
end
books = Base64.decode64(ENV.fetch("BOOKS", "")).force_encoding("UTF-8").lines.map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.map do |line|
  title, author, publisher, isbn = line.split("|").map(&:strip)
  Shelf.new(title, author.presence, publisher.presence, isbn.to_s.delete("^0-9Xx").presence)
end

profile = CollectingProfile.current
$artists = profile.owned_artist_counts
$favourites = profile.favourite_artists.to_set
def artist(names)
  Array(names).flat_map { |n| n.to_s.split(", ") }.reject(&:blank?).map { |n| "#{n}#{" (#{"★ " if $favourites.include?(n)}#{$artists[n]} owned)" if $artists[n]}" }.join(" + ").presence || "artist unknown"
end

# --- his catalogue --------------------------------------------------------
ratings = Review.where.not(rating: nil).pluck(:work_id, :rating).to_h.transform_values(&:to_f)
authors_of = WorkContributor.where(role: "author").joins(:contributor).pluck(:work_id, "contributors.name").group_by(&:first).transform_values { |r| r.map(&:last) }
owned = Copy.where(disposition: "owned").joins(edition: :edition_contents).distinct.pluck("edition_contents.work_id").to_set
finished = Reading.where(status: "completed").distinct.pluck(:work_id).to_set
wanted = Want.pluck(:work_id).to_set
of_author = Hash.new { |h, k| h[k] = [] }
authors_of.each { |id, names| names.each { |n| of_author[n] << id } }

if ENV["TASTE"] == "1"
  mean = ratings.values.sum / [ ratings.size, 1 ].max
  # Only what ISFDB knows: his woodworking and business books say nothing here.
  fiction = Work.where.not(literary_form: "nonfiction").where(id: WorkIdentifier.where(id_type: "isfdb_title").select(:work_id)).pluck(:id).to_set
  scored = of_author.filter_map { |name, ids| (r = ids.filter_map { |i| ratings[i] if fiction.include?(i) }).any? && [ name, r.sum / r.size, r.size, ((2 * mean) + r.sum) / (2 + r.size) ] }
  show = ->(list) { list.map { |n, avg, count, _| "#{n} #{avg.round(1)}×#{count}" }.join(", ") }
  titles = Work.where(id: ratings.select { |id, r| r >= 4.5 && fiction.include?(id) }.keys).pluck(:id, :title)
  puts "== HIS TASTE (rating × books rated; his average is #{mean.round(1)})"
  puts "Rates highest: #{show.(scored.sort_by { |s| -s[3] }.first(40))}"
  puts "Rates lowest: #{show.(scored.sort_by { |s| s[3] }.first(15))}"
  puts "Owns most of: #{of_author.transform_values { |ids| ids.count { |i| owned.include?(i) && fiction.include?(i) } }.sort_by { |_, n| -n }.first(30).map { |a, n| "#{a} #{n}" }.join(", ")}"
  puts "Loved (4.5+): #{titles.map { |id, t| "#{t}/#{WorkMatcher.surname(authors_of[id]&.first.to_s)}" }.join("; ")}"
  puts "Favourite cover artists (editions owned): #{$artists.select { |a, _| $favourites.include?(a) }.map { |a, n| "#{a} #{n}" }.join(", ")}"
  puts
end

titles = Work.books.pluck(:id, :title) + WorkAlternateTitle.where.not(title: nil).pluck(:work_id, :title)
known = titles.map { |id, title| [ id, WorkMatcher.key(WorkMatcher.short(title)), (authors_of[id] || []).map { |n| WorkMatcher.surname(n) } ] }
# His book of that title and author; a letter or two out counts, as spines are misread.
find = lambda do |book|
  by = known.select { |_, _, names| book.surname.nil? || names.include?(book.surname) }
  hit = by.select { |_, key, _| key == book.key }
  hit = by.select { |_, key, _| book.key.length > 7 && DidYouMean::Levenshtein.distance(key, book.key) <= 2 } if hit.empty? && book.surname
  hit.map(&:first).uniq
end
# --- ISFDB ----------------------------------------------------------------
DEADLINE = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 40
queue = Queue.new
books.each { |b| queue << b }
found, failed = {}, {}
client = Isfdb::Client.new
# An Ace double is both its books: "Code Duello / The Age of Ruin".
titled = ->(row, book) { [ row["title"], *row["title"].to_s.split(" / ") ].any? { |t| WorkMatcher.key(WorkMatcher.short(t)) == book.key } }
search = lambda do |book, isfdb|
  title = WorkMatcher.short(book.title).strip
  rows = isfdb.search([ title, book.surname ].compact.join(" ")).select { |r| book.surname.nil? || Array(r["authors"]).any? { |a| WorkMatcher.surname(a) == book.surname } }
  same = rows.select { |r| titled.(r, book) }.presence || rows.select { |r| WorkMatcher.key(r["title"]).include?(book.key) }
  # The author misread, or not an author at all (Perry Rhodan): the title alone.
  same.presence || (book.surname ? isfdb.search(title).select { |r| titled.(r, book) } : [])
end
Array.new(8) do
  Thread.new do
    while (book = (queue.pop(true) rescue nil))
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) > DEADLINE
        failed[book] = "not asked, out of time"
        next
      end
      begin
        found[book] = search.(book, client)
      rescue StandardError => e
        failed[book] = "ISFDB: #{e.class}"
      end
    end
  end
end.each(&:join)

# And by ISFDB's ids: under another name he has it as Kate Elliott's, and the
# spine says Alis A. Rasmussen.
by_title = WorkIdentifier.where(id_type: "isfdb_title", value: found.values.flatten.filter_map { |r| r["_isfdb_title_id"]&.to_s }.uniq).pluck(:value, :work_id).to_h
by_pub = ProviderEdition.where(provider: "isfdb", provider_id: found.values.flatten.filter_map { |r| r["_isfdb_pub_id"]&.to_s }.uniq).pluck(:provider_id, :work_id).to_h
his = books.to_h do |book|
  ids = (found[book] || []).flat_map { |r| [ by_title[r["_isfdb_title_id"].to_s], by_pub[r["_isfdb_pub_id"].to_s] ] }.compact.uniq
  ids &= known.select { |_, key, _| key == book.key }.map(&:first) # not the other half of a double
  [ book, (find.(book) | ids) & titles.map(&:first) ]
end
mine = Work.includes(:want, :provider_editions, :ebay_listings, editions: [ :copies, :edition_identifiers ]).where(id: his.values.flatten.uniq).index_by(&:id)

SHORT = { "nel" => "new english library" }.freeze
runs = Hash.new { |h, k| h[k] = Set.new }
on_wishlist = []
entries = BookListEntry.includes(:book_list).to_a
lists_by_id = entries.group_by(&:isfdb_title_id)
lists_by_name = entries.group_by { |e| [ WorkMatcher.key(WorkMatcher.short(e.title)), WorkMatcher.surname(e.author.to_s) ] }
label = ->(p) { [ p["publisher"].to_s.split(" / ").first, p["publish_date"].to_s[/\A\d{4}/] ].compact.join(" ") }

puts "== THE SHELF"
books.each do |book|
  puts "#{book.title} | #{book.author || "?"}"
  rows = found[book] || []
  his[book].filter_map { |id| mine[id] }.each do |work|
    editions = work.editions.select { |e| e.copies.any?(&:owned?) }
    held = editions.map { |e| [ e.publisher, e.publish_date.to_s[/\A\d{4}/], "cover #{artist(e.cover_artist)}", ("(added #{e.created_at.to_date})" if e.created_at > 2.weeks.ago) ].compact.join(" ") }
    puts "  HIS: #{"“#{work.title}” " unless WorkMatcher.key(work.title) == book.key}#{work.statuses.join(", ").presence || "in the catalogue, not owned or wanted"}#{" rated #{ratings[work.id]}" if ratings[work.id]}#{" — owns #{held.join("; ")}" if held.any?}"
    next unless work.want

    on_wishlist << work.title
    covers = WishlistItemView.new(work.want, profile:).hunted_covers
    going = covers.map { |c| "#{c.summary} #{artist(c.artists)}#{(m = Finds.median(c.priced.filter_map(&:total))) && " eBay ~£#{format("%.2f", m / 100.0)}"}" }
    puts "  WISHLIST:#{" target £#{format("%.2f", work.want.target_price / 100.0)}." if work.want.target_price} #{going.any? ? "Wants these covers: #{going.first(8).join("; ")}" : "Any copy, or buy new"}"
  end

  if rows.any?
    by = rows.flat_map { |r| Array(r["authors"]) }.uniq
    puts "  CHECK: ISFDB has it by #{by.first(4).join(", ")}" if book.surname && by.none? { |a| WorkMatcher.surname(a) == book.surname }
    first = rows.min_by { |r| r["publish_date"].to_s.presence || "9999" }
    lists = (rows.map { |r| r["_isfdb_title_id"] }.uniq.flat_map { |id| lists_by_id[id.to_i] || [] } + (lists_by_name[[ book.key, book.surname ]] || [])).uniq
    rows.each { |r| runs[r["series"]] << Integer(r["_isfdb_series_num"] || r["series_num"], exception: false) if r["series"].present? }
    series = rows.filter_map { |r| r["series"].presence && "#{r["series"]}#{" ##{r["_isfdb_series_num"] || r["series_num"]}" if r["_isfdb_series_num"] || r["series_num"]}" }.first
    puts "  BOOK: #{[ "first #{first["publish_date"].to_s[/\A\d{4}/]}", series, *lists.map { |e| "#{e.book_list.short_name} #{e.status} #{e.year}".strip } ].compact.join(", ")}"

    publisher = book.publisher && (SHORT[WorkMatcher.fold(book.publisher)] || WorkMatcher.fold(book.publisher))
    these = book.isbn ? rows.select { |r| [ r["isbn_10"], r["isbn_13"] ].any? { |i| i.to_s.delete("^0-9Xx").include?(book.isbn) } } : []
    sure = these.any?
    these = rows.select { |r| " #{WorkMatcher.fold(r["publisher"])} ".include?(" #{publisher} ") } if these.empty? && publisher
    from = if sure then "THIS PRINTING"
    elsif these.any? then "FROM THIS PUBLISHER"
    else publisher ? "CHECK: none from #{book.publisher}, so maybe another book. PRINTINGS" : "PRINTINGS"
    end
    from = "(ISBN not matched) #{from}" if book.isbn && !sure
    pubs = mine.values_at(*his[book]).compact.flat_map { |w| w.editions.select { |e| e.copies.any?(&:owned?) }.flat_map { |e| e.edition_identifiers.select { |i| i.id_type == "isfdb" }.map(&:value) } }
    shown = these.presence || rows
    by_artist = shown.group_by { |r| artist(r["cover_artists"]) }.map do |who, ps|
      "#{ps.map(&label).uniq.first(4).join(", ")}: #{who}#{" [HE HAS THIS ONE]" if ps.any? { |p| pubs.include?(p["_isfdb_pub_id"].to_s) }}"
    end
    puts "  #{from}: #{by_artist.first(6).join(" ; ")}"
  else
    puts "  ISFDB: #{failed[book] || "nothing by that title and author"}"
  end

  names = his[book].flat_map { |id| authors_of[id] || [] }
  names |= of_author.keys.select { |n| WorkMatcher.surname(n) == book.surname && WorkMatcher.fold(n)[0] == WorkMatcher.fold(book.author)[0] } if book.surname
  names.first(3).each do |name|
    ids = of_author[name]
    rated = ids.filter_map { |i| ratings[i] }
    puts "  AUTHOR: #{name}: owns #{ids.count { |i| owned.include?(i) }}, read #{ids.count { |i| finished.include?(i) }}#{", rates #{(rated.sum / rated.size).round(1)} over #{rated.size}" if rated.any?}#{", wants #{ids.count { |i| wanted.include?(i) }}" if ids.any? { |i| wanted.include?(i) }}"
  end
end

puts "", "== IN ALL (#{books.size} books)"
puts "ON HIS WISHLIST: #{on_wishlist.uniq.join("; ").presence || "none of these"}"
runs.transform_values { |n| n.to_a.compact.sort }.select { |_, n| n.size > 2 }.each { |series, n| puts "SERIES HERE: #{series}: #{n.join(", ")}" }
puts "NOT CHECKED: #{failed.map { |b, why| "#{b.title} (#{why})" }.join("; ")}" if failed.any?
