# Searches eBay for every hunted wishlist book, identifies the printing
# of a batch of new listings, then posts the day's new finds to Discord
# (docs/BARGAIN_HUNTING.md).
class EbaySweepJob < ApplicationJob
  queue_as :default

  # eBay out of reach for longer than Ebay::Client's own retries: the
  # whole job again, twice. The search takes ~9 minutes and comes first,
  # so even a third run, from about 4:30, is done by 05:00
  # (config/recurring.yml). The last failure is raised, and alerts.
  retry_on(*Ebay::Client::TIMEOUTS, wait: 5.minutes, attempts: 3, jitter: 0)

  def perform
    sweep = Ebay::Sweep.run
    Rails.logger.info("eBay sweep: #{sweep}")
    identified = Ebay::PrintingIdentifier.run
    Rails.logger.info("eBay printing identification: #{identified}")
    announced = FindsDigest.run
    "sweep: #{sweep}; identify: #{identified}; new finds announced: #{announced}"
  end
end
