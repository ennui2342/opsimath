module Selling
  # Everything between Mark's photos and his review (docs/SELLING.md,
  # steps 2-5): Claude reads the photos, opsimath finds the printing,
  # takes the condition and description, works out the postage, gathers
  # comparable listings and prices it. Ends `identified` (ready for
  # review), `donate` (worth under the minimum) or `problem` with a note.
  # Without an Anthropic key it leaves the book photographed, to be
  # prepared once there is one.
  class Prepare
    def self.run(item, **) = new(**).run(item)

    def initialize(reader: Reader, identify: Identify.new, comparables: Comparables.new, settings: SellingSettings.current)
      @reader = reader
      @identify = identify
      @comparables = comparables
      @settings = settings
    end

    def run(item)
      return item unless @reader.ready?

      reading = @reader.read(item)
      item.update!(reading:, condition: reading["condition"], faults: Array(reading["faults"]),
                   value_notes: Array(reading["value_notes"]), description: reading["description"])
      return problem(item, "Couldn't find this printing in ISFDB or Open Library — choose it by hand.") unless @identify.run(item)

      item.update!(postage_class: Postage.classify(binding: item.binding, page_count: item.page_count,
                                                   spine_width_mm: reading["spine_width_mm"]))
      price!(item)
    rescue Anthropic::Client::Error, Ebay::Error => e
      problem(item, "#{e.class.name.demodulize}: #{e.message}")
    end

    # Comparables and a price, for a book whose printing is known; again
    # when Mark changes the printing or the condition.
    def price!(item)
      @comparables.run(item)
      result = Pricer.price(item.reload, settings: @settings)
      return problem(item, "No comparable copies on eBay to price it by — set a price.", status: "identified") unless result

      item.update!(start_price: result.start, floor_price: result.floor, pricing: result.evidence, note: nil,
                   status: result.start < @settings.minimum_pence ? "donate" : "identified")
      item.reprice!(result.start, reason: "starting price") unless item.status == "donate"
      item
    end

    private

    def problem(item, note, status: "problem")
      item.update!(status:, note:)
      item
    end
  end
end
