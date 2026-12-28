# Searches eBay for every hunted wishlist book and each magazine with issues
# wanted, identifies the printing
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
    magazines = Ebay::PeriodicalSweep.run
    Rails.logger.info("eBay magazines: #{magazines}")
    identified = Ebay::PrintingIdentifier.run
    Rails.logger.info("eBay printing identification: #{identified}")
    announced = FindsDigest.run
    # After the rest, which doesn't depend on it: failing is what alerts.
    raise Ebay::Error, "magazines not searched: #{magazines.failed.join(', ')}" if magazines.failed.any?

    "sweep: #{sweep}; magazines: #{magazines}; identify: #{identified}; new finds announced: #{announced}"
  end
end
