# What an edition is to Mark — the book page's "Owned ▾" (docs/CATALOG.md).
# The interface talks only about editions; a Copy is the table behind
# this: whether he has, had or never had the printing, and when / where /
# for how much he got it. An edition can have several: the copy he keeps
# and the worse ones it replaced, which stay on record when they're sold
# (docs/SELLING.md, "The catalogue"; one per edition until 2026-12-14).
# The edition's status is its best copy's — the one he has — and this
# reads and writes that copy, never a retired one.
#
# STATUSES: a copy's disposition, plus "not_mine" — a printing read from a
# library or borrowed, never owned — which is an edition with no copy.
module EditionHolding
  STATUSES = Copy::DISPOSITION_LABELS.merge("not_mine" => "Not mine").freeze
  DETAILS = %i[acquired_date acquired_price acquired_source condition notes].freeze

  # Best first: an owned copy is the edition's, ahead of any it replaced.
  RANK = %w[owned replaced sold given_away lost].freeze

  def self.status(edition) = copy(edition)&.disposition || "not_mine"

  def self.copy(edition) = edition.copies.min_by { |c| [ RANK.index(c.disposition) || RANK.size, c.id ] }

  def self.update(edition, status:, details: {})
    was = status(edition)
    status = status.presence_in(STATUSES.keys) || was
    Copy.transaction do
      if status == "not_mine"
        # A copy that was sold stays: it was his, and the sale says so.
        gone = edition.copies.where.not(id: SaleItem.where.not(copy_id: nil).select(:copy_id))
        Reading.where(copy_id: gone.select(:id)).update_all(copy_id: nil)
        gone.destroy_all
      else
        (copy(edition) || edition.copies.build).update!(details.to_h.slice(*DETAILS).merge(disposition: status))
      end
    end
    work = edition.works.first
    label = "#{CatalogueEvent.title(work)} (#{CatalogueEvent.edition_label(edition)})"
    if was != status
      CatalogueEvent.record(kind: "status", work:, summary: "#{label}: #{STATUSES[was].downcase} → #{STATUSES[status].downcase}")
    elsif details.to_h.compact_blank.any?
      CatalogueEvent.record(kind: "details", work:, summary: "#{label}: purchase details updated")
    end
  end
end
