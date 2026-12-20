# The book's rating and review, on its page (docs/DATA_MODEL.md, "Review").
# One per book: written, revised over rereads, or cleared back to a rating
# alone. Published reviews are simply edited for now — the publishing flow
# to scifipraxis isn't designed yet (2026-12-20).
class ReviewsController < ApplicationController
  def update
    work = Work.find(params[:work_id])
    review = work.review || work.build_review
    review.assign_attributes(params.require(:review).permit(:rating, :text).tap { |p| p.each { |k, v| p[k] = v.presence } })
    review.text = review.text&.strip.presence
    if review.save
      rating = " (#{review.rating.to_i}★)" if review.rating
      CatalogueEvent.record(kind: "reading", work:, summary: "#{work.title}: review updated#{rating}")
      redirect_to work_path(work), notice: "Review saved."
    else
      redirect_to work_path(work), alert: review.errors.full_messages.to_sentence
    end
  end
end
