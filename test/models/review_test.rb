require "test_helper"

# One review per book, holding the book's rating (docs/DATA_MODEL.md, "Review").
class ReviewTest < ActiveSupport::TestCase
  setup do
    @work = Work.create!(title: "Jade City", literary_form: "novel")
    @edition = Edition.create!(format: "paperback")
    EditionContent.create!(work: @work, edition: @edition)
  end

  def read(work, rating, finished)
    work.readings.create!(edition: @edition, status: "completed", date_finished: finished, rating:)
  end

  test "the first rated read rates the book; later reads and unrated ones don't change it" do
    @work.readings.create!(edition: @edition, status: "completed", date_finished: Date.new(2024, 1, 1))
    assert_nil @work.reload.review

    first = read(@work, 3, Date.new(2025, 5, 27))
    assert_equal [ 3, nil ], [ @work.reload.review.rating.to_i, @work.review.text ]
    read(@work, 2, Date.new(2026, 11, 13))
    first.update!(rating: 4)
    assert_equal 3, @work.reload.review.rating.to_i
  end

  test "a review without a rating takes the next rated read's" do
    Review.create!(work: @work, text: "Green bones.")
    read(@work, 4, Date.new(2025, 5, 27))
    assert_equal [ 4, "Green bones." ], [ @work.reload.review.rating.to_i, @work.review.text ]
  end

  test "one per book" do
    Review.create!(work: @work, rating: 3)
    assert_not Review.new(work: @work, rating: 2).valid?
  end

  test "combining two records of a book keeps the written review, filling a blank rating from the other" do
    other = Work.create!(title: "Jade City", literary_form: "novel")
    Review.create!(work: @work, rating: 3)
    Review.create!(work: other, text: "Green bones.")

    Review.combine(from: other, into: @work)

    review = Review.where(work: [ @work, other ]).sole
    assert_equal [ @work, 3, "Green bones." ], [ review.work, review.rating.to_i, review.text ]
  end

  test "combining moves a review to a book without one, and refuses two written ones" do
    other = Work.create!(title: "Jade City", literary_form: "novel")
    Review.create!(work: other, rating: 2)
    Review.combine(from: other, into: @work)
    assert_equal 2, @work.reload.review.rating.to_i

    third = Work.create!(title: "Jade City", literary_form: "novel")
    Review.create!(work: third, text: "Mine.")
    @work.review.update!(text: "Also mine.")
    assert_raises(Review::Clash) { Review.combine(from: third, into: @work.reload) }
  end
end

class ReviewsRateBooksTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("reviews:rate_books")
    Rake::Task["reviews:rate_books"].reenable
  end

  test "books rated before reviews held the rating get their first rated read's; dry run unless APPLY=1" do
    work = Work.create!(title: "Jade City", literary_form: "novel")
    edition = Edition.create!(format: "paperback")
    EditionContent.create!(work:, edition:)
    # As things stood before: readings rated, no review (skipping the callback).
    [ [ 2, Date.new(2026, 11, 13) ], [ 3, Date.new(2025, 5, 27) ] ].each do |rating, finished|
      Reading.insert!({ work_id: work.id, edition_id: edition.id, status: "completed", date_finished: finished, rating:, created_at: Time.current, updated_at: Time.current })
    end
    written = Work.create!(title: "Fonda", literary_form: "novel")
    Review.create!(work: written, text: "Unrated words.")
    Reading.insert!({ work_id: written.id, edition_id: edition.id, status: "completed", rating: 5, created_at: Time.current, updated_at: Time.current })

    assert_output(/would rate: 2 books/) { Rake::Task["reviews:rate_books"].invoke }
    assert_nil work.reload.review

    ENV["APPLY"] = "1"
    Rake::Task["reviews:rate_books"].reenable
    assert_output(/rated: 2 books/) { Rake::Task["reviews:rate_books"].invoke }
    assert_equal 3, work.reload.review.rating.to_i # the first read, not the latest
    assert_equal [ 5, "Unrated words." ], [ written.reload.review.rating.to_i, written.review.text ]
  ensure
    ENV.delete("APPLY")
  end
end
