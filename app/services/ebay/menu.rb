module Ebay
  # A "choose your own" listing opened up: one listing selling many books or
  # issues, each a choice with its own price, photo and stock. A search shows
  # only its title and one price. Shared by Ebay::Sweep and
  # Ebay::PeriodicalSweep.
  class Menu
    # `label`: what the menu calls it ("Pat Cadigan - Fools"). `summary`: the
    # choice as a search result of its own, for Sweep.listing_attributes.
    Choice = Struct.new(:label, :summary, :in_stock, keyword_init: true) do
      def id = summary["itemId"]
    end

    def self.menu?(summary) = summary["itemGroupType"].present?

    # The listing's id, shared by everything on its menu: "v1|<this>|<choice>".
    def self.group_id(summary) = summary["itemId"].split("|")[1]

    # A menu's rows among some listings.
    def self.rows(listings, group_id) = listings.where("ebay_item_id LIKE ?", "v1|#{group_id}|%")

    # `summary` as searched; `items` from Client#item_group.
    def initialize(summary, items)
      @summary = summary
      @items = items
    end

    def title = @summary["title"].to_s

    # Everything the menu names, sold out or not.
    def choices
      @choices ||= begin
        told = telling
        @items.filter_map do |item|
          label = aspects(item).values_at(*told).compact.uniq.join(", ")
          next if label.blank?

          Choice.new(label:, summary: listing(item, label),
                     in_stock: item.dig("estimatedAvailabilities", 0, "estimatedAvailabilityStatus") != "OUT_OF_STOCK")
        end
      end
    end

    private

    # A choice's photo is its own, never the menu's (the search's thumbnail),
    # and one photo given to every choice shows none of them: a Chalker menu
    # had one picture for 20 books, which would match a cover for each.
    def listing(item, label)
      photo = item.dig("image", "imageUrl")
      photo = nil if photo && photos[photo] > 1
      @summary.merge(item, "title" => "#{label}: #{item['title'] || title}", "thumbnailImages" => nil,
                     "image" => photo && { "imageUrl" => photo }, "itemWebUrl" => item["itemWebUrl"]&.sub(/&amdata=.*\z/, ""))
    end

    def photos = @photos ||= @items.map { |i| i.dig("image", "imageUrl") }.tally

    # The aspects that tell one choice from another ("Issue No", "Author -
    # Title"), not those they share ("Language").
    def telling
      @items.flat_map { |i| aspects(i).keys }.uniq.select { |name| @items.map { |i| aspects(i)[name] }.uniq.size > 1 }
    end

    def aspects(item) = Array(item["localizedAspects"]).to_h { |a| [ a["name"], a["value"] ] }
  end
end
