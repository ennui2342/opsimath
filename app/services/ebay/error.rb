module Ebay
  # Any failed eBay call — Browse (bargain hunting) or the seller APIs
  # (selling) — with eBay's own message. Its own file so it loads with
  # whichever of them is used first.
  class Error < StandardError; end
end
