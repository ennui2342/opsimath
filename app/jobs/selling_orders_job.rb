# Every 15 minutes: has anything sold? (Selling::Orders). Does nothing
# until eBay is connected.
class SellingOrdersJob < ApplicationJob
  queue_as :default

  def perform = Selling::Orders.run
end
