module Selling
  # How a sale book goes in the post (docs/SELLING.md, step 5). Mark wraps
  # paperbacks and drops them in a postbox, so a mass-market paperback
  # thin enough for a Royal Mail Large Letter wrapped (25 mm, less the
  # wrap) goes as one; a thicker one, or a trade paperback, as a small
  # parcel; a hardback he does by hand.
  module Postage
    LARGE_LETTER_SPINE_MM = 22
    LARGE_LETTER_PAGES = 400 # when the spine wasn't measured

    def self.classify(binding:, page_count:, spine_width_mm:)
      case binding.to_s.downcase
      when "hc" then "bespoke"
      when "tp" then "small_parcel"
      else
        thin = spine_width_mm ? spine_width_mm.to_f <= LARGE_LETTER_SPINE_MM : page_count.to_i <= LARGE_LETTER_PAGES
        thin ? "large_letter" : "small_parcel"
      end
    end
  end
end
