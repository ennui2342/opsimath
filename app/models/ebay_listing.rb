# One eBay listing seen for a hunted wishlist book (docs/BARGAIN_HUNTING.md),
# or a comparable for a book Mark is selling (docs/SELLING.md — a
# `sale_item` in place of the `work`), or issues of a magazine he wants some
# of (docs/MAGAZINES.md — a `periodical`, written by Ebay::PeriodicalSweep).
# The others are written by Ebay::Sweep and Selling::Comparables, identified by Ebay::PrintingIdentifier. Kept after
# the listing ends: these rows are the per-printing price history.
class EbayListing < ApplicationRecord
  belongs_to :work, optional: true
  belongs_to :sale_item, optional: true
  belongs_to :periodical, optional: true

  validate { errors.add(:base, "needs a work, a sale item or a magazine") unless work_id || sale_item_id || periodical_id }

  scope :live, -> { where(ended_at: nil) }
  # Live, and neither dismissed nor some other book.
  scope :showing, -> { live.where(status: "new") }
  scope :for_wants, -> { where.not(work_id: nil) }
  scope :unidentified, -> { where(identified_by: nil) }

  def auction? = buying_options.include?("AUCTION")

  EBAY_HOST = /\A(www\.)?ebay\.(co\.uk|com)\z/

  # The listing URL, only if it's an https eBay link — it comes from
  # eBay's API, and anything else (a javascript: URL) must never reach an
  # href. Views link with this, never with `url`.
  def link
    uri = URI.parse(url.to_s)
    url if uri.is_a?(URI::HTTPS) && uri.host.to_s.match?(EBAY_HOST)
  rescue URI::InvalidURIError
    nil
  end

  # What it would cost now, delivered: the current bid for an auction
  # (the Buy It Now price if it has one), postage included when known.
  def total
    base = auction? && current_bid ? current_bid : price
    base && base + shipping.to_i
  end

  def printings
    work.provider_editions.select { |p| p.isfdb_pub_id && matched_pub_ids.include?(p.isfdb_pub_id) }
  end
end
