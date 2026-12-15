# Selling duplicates and replaced copies (docs/SELLING.md): the camera page
# that starts a book, the review screen, and the lists — to review, on
# sale, to post, sold, to donate.
class SalesController < ApplicationController
  TABS = {
    "review" => [ "To review", %w[photographed identified problem] ],
    "on_sale" => [ "On sale", %w[listed] ],
    "to_post" => [ "To post", %w[sold] ],
    "sold" => [ "Sold", %w[posted] ],
    "donate" => [ "To donate", %w[donate withdrawn] ]
  }.freeze

  before_action :set_item, except: %i[index new start list_ready]

  def index
    @tab = TABS.key?(params[:tab]) ? params[:tab] : "review"
    @counts = SaleItem.group(:status).count
    @items = SaleItem.where(status: TABS[@tab].last).with_attached_photos.order(updated_at: :desc)
    @lister_ready = Selling::Lister.new.ready?
  end

  # The camera page; with `edition_id`, for selling a catalogued copy — his
  # own (the book page's "Sell this copy") or one he replaced — its
  # printing already known.
  def new
    @edition = Edition.find_by(id: params[:edition_id])
  end

  # The first photo of a book: the book, with it.
  def start
    edition = Edition.find_by(id: params[:edition_id])
    @item = SaleItem.create!(status: "photographed", **(edition ? from_edition(edition) : {}))
    add_photo
  end

  def add_photo
    file = params.require(:photo)
    @item.photos.attach(file)
    render json: { id: @item.id, photos: @item.photos.count, thumb: url_for(@item.photos.attachments.last.variant(resize_to_limit: [ 200, 200 ])) }
  end

  # Done photographing: read, identify and price it in the background.
  def submit
    SaleItemPrepareJob.perform_later(@item) if @item.photos.attached?
    respond_to do |format|
      format.json { render json: { ok: true } }
      format.html { redirect_to sales_path, notice: "#{@item.display_title} is being prepared." }
    end
  end

  def prepare
    SaleItemPrepareJob.perform_later(@item)
    redirect_to sale_path(@item), notice: "Reading the photos again — refresh in a minute."
  end

  def show
    @settings = SellingSettings.current
    @lister_ready = Selling::Lister.new.ready?
  end

  def update
    attributes = item_params
    price = attributes.delete(:price)
    @item.update!(attributes)
    text_changed = (@item.saved_changes.keys & %w[description faults condition]).any?
    Selling::Lister.new.refresh(@item) if @item.status == "listed" && text_changed
    if price && price != @item.price
      Selling::Lister.new.update_price(@item, price) if @item.status == "listed" # eBay first, so they never disagree
      @item.reprice!(price, reason: "set by hand")
    end
    redirect_to sale_path(@item), notice: "Saved."
  rescue Ebay::Error => e
    redirect_to sale_path(@item), alert: "Saved here, but eBay said: #{e.message}"
  end

  # Another printing; a book not yet listed is priced again (one already
  # on eBay keeps its price — its comparables follow the printing).
  def choose_printing
    Selling::CatalogueLink.unlink(@item)
    Selling::Identify.choose(@item, params[:candidate])
    @item.update!(note: @item.note.to_s.sub(/\. Printing uncertain.*\z/, "").presence) # he's chosen it: no longer uncertain
    if %w[listed sold posted].include?(@item.status)
      Selling::CatalogueLink.link(@item.reload)
      return redirect_to(sale_path(@item), notice: "Printing changed.")
    end

    Selling::Prepare.new.price!(@item.reload)
    redirect_to sale_path(@item), notice: "Printing changed and priced again."
  end

  def list
    Selling::Lister.new.list(@item)
    redirect_to sale_path(@item), notice: "Listed on eBay."
  rescue Ebay::Error, ArgumentError => e
    redirect_to sale_path(@item), alert: e.message
  end

  # Every reviewed book that's ready, listed in the background.
  def list_ready
    items = SaleItem.where(status: "identified").select(&:ready?)
    items.each { |i| SaleListJob.perform_later(i) }
    redirect_to sales_path(tab: "on_sale"), notice: "Listing #{items.size} #{'book'.pluralize(items.size)} — they'll appear here as eBay takes them."
  end

  def hold
    @item.update!(price_held: !@item.price_held)
    redirect_to sale_path(@item), notice: @item.price_held ? "Held at this price." : "Price cuts resumed."
  end

  def withdraw = end_with("withdrawn", "Taken off sale.")

  def donate = end_with("donate", "Marked to donate.")

  def posted
    Selling::Orders.posted!(@item)
    redirect_to sales_path(tab: "to_post"), notice: "#{@item.display_title} posted — eBay told."
  rescue Ebay::Error => e
    redirect_to sale_path(@item), alert: e.message
  end

  # The catalogue copy he's selling, or a spare (he keeps a better one):
  # what the catalogue keeps when it goes (Selling::CatalogueLink).
  def catalogue
    mine = params[:mine] == "1"
    linked = @item.copy.present?
    Selling::CatalogueLink.unlink(@item) if linked
    @item.update!(catalogue_link: @item.catalogue_link.merge("mine" => mine))
    Selling::CatalogueLink.link(@item, mine:) if linked
    redirect_to sale_path(@item), notice: mine ? "Selling your catalogue copy." : "Selling a spare — your catalogue copy stays."
  end

  def destroy
    return redirect_to(sale_path(@item), alert: "Take it off eBay first.") if @item.status == "listed"

    Selling::CatalogueLink.unlink(@item)
    @item.destroy!
    redirect_to sales_path, notice: "Deleted."
  end

  private

  def set_item = @item = SaleItem.find(params[:id])

  def item_params
    permitted = params.require(:sale_item).permit(:condition, :description, :postage_class, :faults)
    permitted[:faults] = permitted[:faults].to_s.lines.map(&:strip).compact_blank if permitted.key?(:faults)
    %i[price floor_price postage_pence].each do |field|
      next unless params[:sale_item].key?(field)

      pounds = params[:sale_item][field].to_s.delete("£").strip
      permitted[field] = pounds.blank? ? nil : (BigDecimal(pounds) * 100).round
    end
    permitted
  end

  def end_with(status, notice)
    Selling::Lister.new.end_listing(@item) if @item.status == "listed"
    @item.update!(status:)
    redirect_to sales_path, notice:
  rescue Ebay::Error => e
    redirect_to sale_path(@item), alert: e.message
  end

  # ISFDB's binding code for a catalogued edition's format.
  def binding_of(edition)
    return "hc" if edition.hardcover?
    return unless edition.paperback?

    edition.try(:format_detail).to_s.match?(/trade|tpb|large/i) ? "tp" : "pb"
  end

  # A catalogued edition's printing, for selling his copy of it: the one
  # he has, or else the one he replaced — that copy, so the sale is linked
  # from the start (Selling::CatalogueLink) and its printing kept.
  def from_edition(edition)
    isfdb = edition.edition_identifiers.find { |i| i.id_type == "isfdb" }&.value
    work = edition.works.first
    copy = EditionHolding.copy(edition)
    copy = nil unless copy&.owned? || copy&.replaced?
    { provider: isfdb ? "isfdb" : nil, provider_id: isfdb, title: work&.title, author: work&.contributors&.first&.name,
      publisher: edition.publisher, publish_date: edition.publish_date, binding: binding_of(edition), page_count: edition.page_count,
      isbn13: edition.edition_identifiers.find { |i| i.id_type == "isbn13" }&.value, cover_artist: edition.cover_artist, work:,
      copy:, catalogue_link: { "from_edition" => edition.id, "mine" => copy&.owned? || nil }.compact }.compact
  end
end
