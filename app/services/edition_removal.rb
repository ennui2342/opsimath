# Deleting an edition that was a mistake — a duplicate, or added in error
# (the book page's edition panel; getting rid of a book is its status, not
# this). Its copy goes with it; its readings move to another edition of
# the book (`move_to:`) or go too (`move_to: nil`); reviews belong to the
# book and stay either way. Queued decisions
# about it are closed as moot. Refused for a book's only edition, and for
# an edition another book shares (an omnibus), which would vanish from
# that book too, and for one with a copy on eBay or sold there, which the sale
# would lose. Edition, Copy and Reading keep paper_trail versions, so a
# removal can be reconstructed.
class EditionRemoval
  class Refused < StandardError; end

  def self.run(edition, work:, move_to: nil)
    raise Refused, "This is the book's only edition." if work.editions.where.not(id: edition.id).none?
    raise Refused, "Another book shares this edition." if edition.works.where.not(id: work.id).exists?
    raise Refused, "It's on eBay, or was sold there." if sale?(edition)
    raise Refused, "That's not another edition of this book." if move_to && (move_to == edition || !work.editions.include?(move_to))

    label = CatalogueEvent.edition_label(edition)
    Edition.transaction do
      decisions(edition).each { |d| d.update!(status: "rejected", resolved_at: Time.current) }
      if move_to
        edition.readings.each { |r| r.update!(edition: move_to, copy: EditionHolding.copy(move_to)) }
      else
        edition.readings.each(&:destroy!)
      end
      edition.copies.reload.each(&:destroy!)
      edition.reload.destroy!
      CatalogueEvent.record(kind: "edition_deleted", work:, summary: "#{work.title}: deleted the #{label} edition#{" (its readings moved)" if move_to}")
    end
  end

  def self.sale?(edition) = SaleItem.exists?(copy_id: Copy.where(edition:).select(:id))

  def self.decisions(edition)
    PendingDecision.pending.where("payload->>'entity_type' = 'Edition' AND payload->>'entity_id' = ?", edition.id.to_s)
  end
end
