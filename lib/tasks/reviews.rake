namespace :reviews do
  # The book's rating is its review's (docs/DATA_MODEL.md, "Review",
  # 2026-12-20). Books read and rated before that have no review, or one
  # with no rating: each gets the rating of its first rated read — what
  # Reading#rate_the_book would have done at the time. Once run, nothing
  # needs a fallback to readings. Dry run unless APPLY=1.
  desc "Rate books from their first rated read (APPLY=1)"
  task rate_books: :environment do
    apply = ENV["APPLY"] == "1"
    first = Reading.where.not(rating: nil).where.not(work_id: Review.where.not(rating: nil).select(:work_id))
                   .order(Arel.sql("work_id, coalesce(date_finished, date_started), id")).to_a.group_by(&:work_id).transform_values(&:first)
    works = Work.where(id: first.keys).includes(:review).index_by(&:id)
    puts "#{apply ? 'rated' : 'would rate'}: #{first.size} books"
    first.each do |work_id, reading|
      work = works.fetch(work_id)
      puts "  ##{work_id} #{work.title.truncate(45)} — #{reading.rating.to_i}★ (read #{reading.date_finished || reading.date_started || 'undated'})#{'; review already written' if work.review}"
      (work.review || work.build_review).update!(rating: reading.rating) if apply
    end
  end
end
