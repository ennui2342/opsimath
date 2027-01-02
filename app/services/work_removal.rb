# Removing a book from the catalogue entirely — a duplicate ("Books of
# Blood Volume 1" beside "…Volume One") or one added by mistake (the book
# page; getting rid of a book Mark owned is its editions' status, not
# this). Its editions go with it, except one another book shares (an
# omnibus), which only loses its link to this book. Its readings and
# reviews move to another book (`move_to:`, the duplicate kept) — readings
# onto that book's first edition — or, without one, readings and a
# rating-only review are deleted, and a book with a written review is
# refused: a review is never lost by accident. So is one with a copy on eBay or
# sold there, unless there's a book to move it to: the edition goes with it, so
# the sale keeps its copy (docs/SELLING.md, "The catalogue").
# Queued decisions about the book or its editions close as moot. Work,
# Edition, Copy, Reading and Review keep paper_trail versions.
class WorkRemoval
  class Refused < StandardError; end

  def self.run(work, move_to: nil)
    raise Refused, "That's this book." if move_to == work
    raise Refused, "Move its review to another book first — it's not deleted with it." if move_to.nil? && work.review&.written?
    raise Refused, "#{move_to.title} has no edition to move the readings onto." if move_to && work.readings.any? && move_to.editions.none?

    raise Refused, "It's on eBay, or was sold there: move it to another book instead." if move_to.nil? && work.editions.any? { |e| EditionRemoval.sale?(e) }

    title = work.title
    Work.transaction do
      move_or_delete_readings(work, move_to)
      move_to ? Review.combine(from: work, into: move_to) : work.review&.destroy!
      work.editions.to_a.each { |edition| remove_edition(edition, work, move_to) }
      SaleItem.where(work:).update_all(work_id: move_to&.id)
      decisions(work).each { |d| d.update!(status: "rejected", resolved_at: Time.current) }
      # The legacy wishlist's rows (no model any more, but its foreign key remains).
      Work.connection.delete(Work.sanitize_sql([ "DELETE FROM wishlist_items WHERE work_id = ?", work.id ])) if Work.connection.table_exists?(:wishlist_items)
      work.reload.destroy!
      CatalogueEvent.record(kind: "work_deleted", work: move_to,
                            summary: "Removed “#{title}” from the catalogue#{" (its readings and reviews moved to “#{move_to.title}”)" if move_to}")
    end
  end

  def self.move_or_delete_readings(work, move_to)
    if move_to
      target = move_to.editions_in_order.first
      work.readings.each { |r| r.update!(work: move_to, edition: target, copy: EditionHolding.copy(target)) }
    else
      work.readings.each(&:destroy!)
    end
  end

  def self.remove_edition(edition, work, move_to)
    if edition.works.where.not(id: work.id).exists?
      EditionContent.where(edition:, work:).destroy_all
    elsif EditionRemoval.sale?(edition)
      EditionContent.where(edition:, work:).update_all(work_id: move_to.id)
    else
      EditionRemoval.decisions(edition).each { |d| d.update!(status: "rejected", resolved_at: Time.current) }
      edition.copies.each(&:destroy!)
      edition.reload.destroy!
    end
  end

  def self.decisions(work)
    PendingDecision.pending.where("payload->>'entity_type' = 'Work' AND payload->>'entity_id' = ?", work.id.to_s)
  end

  # Books the readings and reviews could go to: the same author's others.
  def self.candidates(work)
    Work.joins(:work_contributors).where(work_contributors: { contributor_id: work.work_contributors.select(:contributor_id) })
        .where.not(id: work.id).distinct.order(:title)
  end
end
