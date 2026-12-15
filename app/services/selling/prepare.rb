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
      # Started from his catalogued edition, the printing's known: the
      # photos give its condition, not a second guess at which it is.
      known = item.catalogue_link["from_edition"].present?
      return problem(item, "Couldn't find this printing in ISFDB or Open Library — choose it by hand.") unless known || @identify.run(item)

      item.update!(postage_class: Postage.classify(binding: item.binding, page_count: item.page_count,
                                                   spine_width_mm: reading["spine_width_mm"], measured: reading["spine_measured"] == true))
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

      special = item.value_notes.grep(SPECIAL).first
      if special && result.start < @settings.minimum_pence
        # A signed first printing priced from 21 unsigned copies came out
        # at £1.28 and was sent to donate (The Burning Dark, 2026-12-14):
        # what makes it worth more, the comparables don't have. Mark prices it.
        return item.update!(start_price: nil, floor_price: @settings.minimum_pence, pricing: result.evidence, status: "identified",
                            note: "#{special.capitalize} — ordinary copies go for about #{gbp(result.evidence['target_total'])} delivered, " \
                                  "and there's nothing like it on eBay to compare. Set the price.") && item
      end

      item.update!(start_price: result.start, floor_price: result.floor, pricing: result.evidence,
                   note: (special && "Priced as an ordinary copy, but: #{special} — check the price."),
                   status: result.start < @settings.minimum_pence ? "donate" : "identified")
      item.reprice!(result.start, reason: "starting price") unless item.status == "donate"
      item
    end

    # What makes a copy worth more than the comparables: Claude's value notes.
    SPECIAL = /\b(signed|inscribed|limited|numbered)\b/i

    private

    def gbp(pence) = format("£%.2f", pence.to_i / 100.0)

    def problem(item, note, status: "problem")
      item.update!(status:, note:)
      item
    end
  end
end
