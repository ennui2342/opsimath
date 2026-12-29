namespace :series do
  desc "Replace the Goodreads series with ISFDB's: prints the plan; APPLY=1 does it (DROP='12 34': also those with a book ISFDB files nowhere)"
  task retire_goodreads: :environment do
    retirement = GoodreadsSeriesRetirement.new
    n = ->(num) { num ? " ##{format('%g', num)}" : "" }
    clean, apart = retirement.plan.partition(&:clean?)
    { "Replaced by ISFDB's" => clean, "To decide: a book ISFDB files in no series" => apart }.each do |heading, entries|
      puts "## #{heading} (#{entries.size})"
      entries.each do |e|
        puts "- #{e.series.name} [#{e.series.id}]#{' (no books)' if e.rows.empty?}"
        e.rows.each { |r| puts "  - #{r.work.title}#{n.(r.position)} -> #{r.homeless? ? 'no series' : "#{r.series_name}#{n.(r.series_num)}"}" }
      end
    end
    puts "## Numbers taking ISFDB's (#{retirement.renumberings.size})"
    retirement.renumberings.each { |r| puts "- #{r.membership.work.title}: #{r.membership.series.name}#{n.(r.membership.position)} -> #{n.(r.to).presence || ' no number'}" }
    puts retirement.run(drop: ENV["DROP"].to_s.split.map { |id| Integer(id) }).inspect if ENV["APPLY"] == "1"
  end
end
