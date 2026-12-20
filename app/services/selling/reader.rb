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
      guess. The ISBN is by a barcode (usually on the back, sometimes
      inside the front cover) or on the copyright page;
      many older paperbacks have none. Copy the printing statement from the
      copyright page as written ("First published in Great Britain 1969 …
      Reprinted 1977").

      The seller's fingers are the scale: a finger is about 20 mm wide at
      its base, a little less towards the tip. In the spine photo the book
      may lie along a finger, or across the fingers with the spine facing
      up; either way a finger is right at the spine and in the same plane,
      so compare the spine's width with the finger's width. It needn't be
      held flat against the spine. Record the closed book's thickness
      (spine_width_mm) and that you measured it (spine_measured: true).
      Only when no finger or other scale is beside the spine in any photo,
      estimate, and spine_measured is false.

      Begin by saying what each photo shows (photos). When a photo shows
      the book open at a cover, tell which cover from the way it opens,
      not from what's printed on it. The front cover
      opens to the left: a cover lying to the left of the pages, facing
      the first leaves (praise, title, half-title), is the inside front
      cover. The back cover opens to the right and faces the last pages.
      American mass-market paperbacks often print a barcode and price
      inside the front cover, so a barcode doesn't make it the back.

      Check the book is square. The head and tail photos look along the
      top and bottom edges, the covers running across the photo as two
      lines with the pages between them. On a sound book the two covers
      end level at each end, so the edge is a rectangle. Compare them at
      both ends: if one cover stops short of the other at the spine end
      and the fore-edge slants the same way, the whole block has sheared
      into a parallelogram and the spine leans (is cocked). Even a few
      millimetres of slant across the book's thickness is a lean. It is a
      fault every buyer wants to know: note it ("slight spine lean"), and
      it keeps a book out of very_good. It's a judgement on the edge
      photos you have, not something to leave unchecked.

      The edge photos are taken with the book held in one hand, and a
      paperback's cover flexes: a cover springing a little away from the
      pages there is how it's held, not damage. Call a cover lifting,
      loose or detached only where its hinge is visibly split or the
      cover has come away from the spine. Holding the book that way can
      also tilt one photo's outline, so a lean is only a lean when the
      head and tail photos both show it (they slant opposite ways, as
      the same block seen from either end); one cover splaying off the
      pages at the fore-edge, in one photo only, is neither a lean nor
      damage.

      Grade conservatively, as a careful seller would, using eBay's book
      conditions:
      - like_new: unread or as new, no visible wear;
      - very_good: light wear only, no marks, tight square spine, minimal
        creasing;
      - good: read, with ordinary wear — spine creases, some edge wear,
        light tanning, a slight lean — but complete and sound;
      - acceptable: heavy wear, or faults a buyer must know of (loose pages,
        water damage, heavy foxing, writing) but still readable.
      Note every fault a buyer would want to know: spine creasing, a spine
      lean, rubbing, curled or creased covers, tanned or foxed pages,
      remainder marks, price stickers or their residue, inscriptions,
      stamps, tears, fading (a sun-faded spine or strip of cover).

      Then place the copy within its grade (condition_step): "minus" if
      it is worse than most copies at that grade — a fault a careful
      buyer would mind, such as a faded spine or a sunned strip across a
      cover, or several faults together — "plus" if it is clearly better
      than most, and "typical" otherwise. A fault bad enough for more
      than a minus drops the grade instead. Say why in condition_reason,
      in a few words.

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
        # First, so what each photo shows is settled before anything is
        # read from it (Fearless, 2026-12-18: "READ" inside the front
        # cover went down as the inside back, the barcode beside it
        # taken for the back).
        photos: { type: "array", items: { type: "string" },
                  description: "one line per photo, in order: which part of the book it shows (e.g. 'inside front cover, facing the praise page')" },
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
        spine_lean: { type: "string", enum: %w[none slight marked],
                      description: "from the head and tail photos: is the block a rectangle (none) or a parallelogram?" },
        condition: { type: "string", enum: SaleItem::CONDITIONS.keys },
        condition_step: { type: "string", enum: %w[minus typical plus], description: "worse than, typical of, or better than most copies at this grade" },
        condition_reason: { type: "string", description: "a few words: why this grade and step" },
        faults: { type: "array", items: { type: "string" }, description: "short phrases, e.g. 'light spine creasing'" },
        value_notes: { type: "array", items: { type: "string" },
                       description: "anything that adds value: first printing, signed, notable cover artist credited" },
        description: { type: "string" },
        unchecked: { type: "array", items: { type: "string" },
                     description: "for the seller only: what the photos didn't let you check" },
        identification_confidence: { type: "string", enum: %w[high medium low] }
      },
      required: %w[photos title author format spine_lean condition condition_step condition_reason faults value_notes description
                   identification_confidence]
    }.freeze

    # A second look once Mark has corrected the faults (SaleItemReassessJob):
    # his list is the truth, so only the grade and the description follow.
    REASSESS_SCHEMA = {
      type: "object",
      properties: SCHEMA[:properties].slice(:condition, :condition_step, :condition_reason, :description),
      required: %w[condition condition_step condition_reason description]
    }.freeze

    def self.read(item, client: Anthropic::Client.new) = new(client:).read(item)

    def self.reassess(item, grade: nil, client: Anthropic::Client.new) = new(client:).reassess(item, grade:)

    def self.ready? = Anthropic::Client.configured?

    def initialize(client:)
      @client = client
    end

    # -> the reading, a hash with string keys
    def read(item)
      content = photo_content(item)
      content << { type: "text", text: "Photos of one copy, in the order taken. Record the book, its printing and its condition." }
      # Room to think: the model's thinking counts against max_tokens, and
      # 2000 left it little for judging the photos.
      reading = @client.structured(system: SYSTEM, content:, tool: "record_book", description: "Record the book, this printing and its condition",
                                   schema: SCHEMA, max_tokens: 16_000).deep_stringify_keys
      with_lean_fault(reading)
    end

    # The grade, step and description again, from Mark's corrected faults:
    # The Pastel City's sunned strip and A Storm of Wings' faded spine
    # weren't seen the first time (2026-12-20). `grade:` when he set the
    # grade himself, which stands. -> a hash with string keys
    def reassess(item, grade: nil)
      content = photo_content(item)
      content << { type: "text", text: <<~TEXT }
        Photos of one copy, in the order taken: #{[ item.title, item.author, item.publisher, item.publish_date ].compact_blank.join(', ')}.
        The seller has checked the book in hand. Its faults, complete and correct — take them as given, even where the photos
        don't show them clearly, and don't add, drop or reword any:
        #{item.faults.map { |f| "- #{f}" }.join("
")}
        #{grade ? "The seller has graded it #{SaleItem::CONDITIONS[grade]}: keep that grade, and place it within it." : "Grade it from these faults and the photos, and place it within the grade."}
        Then write the description again, with every one of these faults in it.
      TEXT
      result = @client.structured(system: SYSTEM, content:, tool: "regrade_book", description: "Grade this copy and describe it, from the seller's faults",
                                  schema: REASSESS_SCHEMA, max_tokens: 16_000).deep_stringify_keys
      grade ? result.merge("condition" => grade) : result
    end

    private

    def photo_content(item)
      photos = item.photos.sort_by(&:id).first(MAX_PHOTOS)
      raise ArgumentError, "no photos" if photos.empty?

      photos.each_with_index.flat_map { |p, i| [ { type: "text", text: "Photo #{i + 1}" }, Anthropic::Client.image(shrink(p)) ] }
    end

    # A lean judged from the edge photos is a fault for buyers, even when
    # the model leaves it out of its list.
    def with_lean_fault(reading)
      lean = reading["spine_lean"]
      return reading unless %w[slight marked].include?(lean)
      return reading if Array(reading["faults"]).any? { |f| f =~ /\b(lean|cocked|slant)/i }

      reading.merge("faults" => Array(reading["faults"]) + [ "#{lean} spine lean" ])
    end

    def shrink(photo)
      photo.blob.open do |file|
        ImageProcessing::Vips.source(file).resize_to_limit(PHOTO_EDGE, PHOTO_EDGE).convert("jpeg").saver(quality: 80, strip: true).call.read
      end
    end
  end
end
