namespace :magazines do
  desc "Follow a magazine: magazines:follow['Astounding / Analog',20465 15031 9094] (ISFDB series ids)"
  task :follow, %i[name series_ids] => :environment do |_, args|
    periodical = Periodical.create!(name: args.fetch(:name), isfdb_series_ids: args.fetch(:series_ids).split.map { |id| Integer(id) })
    puts "#{periodical.name}: #{Periodicals::Sync.run([ periodical ])} issues"
  end

  desc "What in each magazine's numbering needs checking"
  task report: :environment do
    Periodical.order(:name).each do |periodical|
      report = Periodicals::Report.new(periodical)
      puts "#{periodical.name}: #{periodical.issues.count} issues, #{periodical.issues.paper.count} on paper"
      puts "  no number: #{report.unnumbered.map(&:name).join('; ')}" if report.unnumbered.any?
      report.repeated.each { |number, issues| puts "  ##{number} twice: #{issues.map(&:name).join('; ')}" }
      puts "  numbers no issue has: #{report.absent.join(', ')}" if report.absent.any?
    end
  end
end
