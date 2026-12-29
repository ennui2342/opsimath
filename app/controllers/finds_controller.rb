# The Finds queue (docs/BARGAIN_HUNTING.md): eBay listings on covers Mark
# wants that are under his target price or well below their cover's
# usual price. Phone-first — Discord notifications will link here.
class FindsController < ApplicationController
  # `by=seller`: the sellers with two or more books Mark wants, find or not,
  # to buy together and save postage; `seller=` is what one of them has.
  # `show=few`: covers with only one or two for sale, too few to judge.
  def index
    for_sale = Finds.for_sale
    @finds = for_sale.select(&:reason)
    @magazines = Periodicals::Offers.with_bargains
    @by_seller = params[:by] == "seller"
    @seller_counts = @finds.filter_map { |f| f.listing.seller }.tally
    @few = Finds.few(for_sale)
    @show_few = params[:show] == "few"
    @sellers = Finds.by_seller(for_sale)
    return if params[:seller].blank?

    @seller = params[:seller]
    @offers = @sellers.fetch(@seller, [])
    render :seller
  end
end
