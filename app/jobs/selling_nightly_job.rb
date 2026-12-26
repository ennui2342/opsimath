# Nightly, for books on sale (docs/SELLING.md): fresh comparable listings
# — which, as listings come and go, become the nearest thing to sold
# prices — then the price cuts (Selling::Repricer).
class SellingNightlyJob < ApplicationJob
  queue_as :default

  # As EbaySweepJob. Running it again is safe: a book whose price was
  # already cut tonight isn't due another cut.
  retry_on(*Ebay::Client::TIMEOUTS, wait: 5.minutes, attempts: 3, jitter: 0)

  def perform
    comparables = Selling::Comparables.new
    SaleItem.where(status: %w[identified listed]).find_each do |item|
      comparables.run(item) if item.title.present?
    rescue Ebay::Error => e
      Rails.logger.warn("selling nightly: comparables for sale item ##{item.id} — #{e.message}")
    end
    Rails.logger.info("selling nightly: #{Selling::Repricer.run}") if Selling::Lister.new.ready?
  end
end
