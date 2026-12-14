module Selling
  # How a sale book goes in the post (docs/SELLING.md, step 5). Mark wraps
  # paperbacks and posts them as Royal Mail Large Letters: up to 25 mm
  # thick, the book wrap's cardboard included (about WRAP_MM). So a
  # paperback — mass-market or trade, both fit a large letter's 353 × 250
  # mm — whose spine is SPINE_LIMIT_MM or less goes as a Large Letter;
  # thicker, a small parcel. Hardbacks he does by hand.
  #
  # Thickness comes from the page count, which ISFDB has for nearly every
  # printing: about LEAF_MM a leaf plus COVERS_MM — Titan's 344-page
  # trade paperback of The Burning Dark is about 20 mm (Mark, 2026-12-14).
  # Claude's estimate from the photos is used only without one: it said
  # 30 mm for that book.
  module Postage
    LARGE_LETTER_MM = 25
    WRAP_MM = 3
    SPINE_LIMIT_MM = LARGE_LETTER_MM - WRAP_MM
    LEAF_MM = 0.11
    COVERS_MM = 1.0
    BORDERLINE_MM = 2

    def self.classify(binding:, page_count:, spine_width_mm:)
      return "bespoke" if binding.to_s.downcase == "hc"

      mm = thickness_mm(page_count:, spine_width_mm:)
      mm.nil? || mm <= SPINE_LIMIT_MM ? "large_letter" : "small_parcel"
    end

    # The closed book's thickness in mm, from its pages if known.
    def self.thickness_mm(page_count:, spine_width_mm:)
      return (page_count.to_i / 2.0 * LEAF_MM + COVERS_MM).round(1) if page_count.to_i.positive?

      spine_width_mm&.to_f
    end

    # Close enough to the limit that Mark should check it fits.
    def self.borderline?(mm) = mm && (mm - SPINE_LIMIT_MM).abs <= BORDERLINE_MM
  end
end
