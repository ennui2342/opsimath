require "image_processing/vips"

module Selling
  # What Claude reads from a sale book's photos (docs/SELLING.md, steps 2
  # and 3): enough to find the printing — ISBN, title, author, publisher,
  # cover price, the printing statement — and its condition as a
  # second-hand bookseller would grade it, with a draft description.
  # Photos are shrunk to PHOTO_EDGE first: the cost is in the pixels.
  class Reader
    PHOTO_EDGE = 1200
    MAX_PHOTOS = 12

    SYSTEM = <<~PROMPT.freeze
      You are an experienced UK second-hand bookseller, preparing a used
      book for sale on eBay UK. You are shown photos of one copy: usually
      the front cover, spine, back cover, the three edges of the text
      block, the copyright page, and close-ups of any damage.

      Identify the book and this printing from what is printed on it — never
      guess. The ISBN is on the back (barcode digits) or the copyright page;
      many older paperbacks have none. Copy the printing statement from the
      copyright page as written ("First published in Great Britain 1969 …
      Reprinted 1977").

      The seller holds the spine photo with a finger alongside the spine:
      the base of the finger is about 20 mm wide. Measure the book's
      thickness against it (spine_width_mm), and say you did
      (spine_measured: true). Without a finger or other scale in shot,
      estimate, and spine_measured is false.

      Grade conservatively, as a careful seller would, using eBay's book
      conditions:
      - like_new: unread or as new, no visible wear;
      - very_good: light wear only, no marks, tight spine, minimal creasing;
      - good: read, with ordinary wear — spine creases, some edge wear,
        light tanning — but complete and sound;
      - acceptable: heavy wear, or faults a buyer must know of (loose pages,
        water damage, heavy foxing, writing) but still readable.
      Note every fault a buyer would want to know: spine creasing, rubbing,
      curled or creased covers, tanned or foxed pages, remainder marks,
      price stickers or their residue, inscriptions, stamps, tears.

      Write the description in plain British English, two to four short
      sentences: what the book is (publisher, year, format, printing if
      known), then its condition honestly, faults included. No hype, no
      "rare", no exclamation marks.

      The faults and the description go to buyers as they are: they
      describe the book, never the photos, and never mention what was or
      wasn't seen, checked or confirmed. Describe only what you can see.
      Anything you couldn't check (no copyright page, edges not shown)
      goes in `unchecked`, for the seller, and nowhere else.
    PROMPT

    SCHEMA = {
      type: "object",
      properties: {
        isbn: { type: [ "string", "null" ], description: "ISBN-10 or ISBN-13, digits (and X) only, if printed" },
        title: { type: "string" },
        author: { type: "string", description: "the author's or editor's name as credited, without 'edited by'" },
        publisher: { type: [ "string", "null" ] },
        cover_price: { type: [ "string", "null" ], description: "as printed, e.g. 75p, £2.99, $1.25" },
        printing_statement: { type: [ "string", "null" ], description: "the copyright page's publication history, as written" },
        year: { type: [ "integer", "null" ], description: "the year of this printing, if the book says" },
        first_printing: { type: [ "boolean", "null" ], description: "true only if the book shows this is the first printing" },
        format: { type: "string", enum: [ "mass-market paperback", "trade paperback", "hardback", "other" ] },
        spine_width_mm: { type: [ "number", "null" ], description: "thickness of the closed book, in millimetres" },
        spine_measured: { type: "boolean", description: "true if measured against the seller's finger (or another scale) in shot" },
        condition: { type: "string", enum: SaleItem::CONDITIONS.keys },
        faults: { type: "array", items: { type: "string" }, description: "short phrases, e.g. 'light spine creasing'" },
        value_notes: { type: "array", items: { type: "string" },
                       description: "anything that adds value: first printing, signed, notable cover artist credited" },
        description: { type: "string" },
        unchecked: { type: "array", items: { type: "string" },
                     description: "for the seller only: what the photos didn't let you check" },
        identification_confidence: { type: "string", enum: %w[high medium low] }
      },
      required: %w[title author format condition faults value_notes description identification_confidence]
    }.freeze

    def self.read(item, client: Anthropic::Client.new) = new(client:).read(item)

    def self.ready? = Anthropic::Client.configured?

    def initialize(client:)
      @client = client
    end

    # -> the reading, a hash with string keys
    def read(item)
      photos = item.photos.sort_by(&:id).first(MAX_PHOTOS)
      raise ArgumentError, "no photos" if photos.empty?

      content = photos.map { |p| Anthropic::Client.image(shrink(p)) }
      content << { type: "text", text: "Photos of one copy, in the order taken. Record the book, its printing and its condition." }
      @client.structured(system: SYSTEM, content:, tool: "record_book", description: "Record the book, this printing and its condition",
                         schema: SCHEMA).deep_stringify_keys
    end

    private

    def shrink(photo)
      photo.blob.open do |file|
        ImageProcessing::Vips.source(file).resize_to_limit(PHOTO_EDGE, PHOTO_EDGE).convert("jpeg").saver(quality: 80, strip: true).call.read
      end
    end
  end
end
