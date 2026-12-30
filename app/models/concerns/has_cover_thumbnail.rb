# A `cover_image` Active Storage attachment (plus HasCoverImage's
# download helper) and one shared, declared `:thumb` variant — ~120x180
# WebP, the size the offline shop-lookup PWA ships (docs/MOBILE.md
# constraint 2). `preprocessed: true` so the thumb is generated when the
# cover is attached rather than on first request, which keeps the
# snapshot export a plain copy with no image work.
module HasCoverThumbnail
  extend ActiveSupport::Concern
  include HasCoverImage

  THUMB_VARIANT = { resize_to_limit: [ 120, 180 ], format: :webp, saver: { quality: 80 } }.freeze

  # ISFDB's picture of a wraparound cover is the whole jacket opened flat,
  # back and front: tiny on a phone, and cut to its middle in a list. Where
  # space is short its front is shown, the right-hand side (Mark, 2026-12-30;
  # 102 of 2,187 covers). By eye over all of those, right for all but Armada's,
  # which isn't a jacket, and is the reason for 1.21.
  FRONT_VARIANT = { resize_to_fill: [ 120, 180, { crop: :high } ], format: :webp, saver: { quality: 80 } }.freeze
  JACKET_VARIANT = { resize_to_limit: [ 480, 256 ], format: :webp, saver: { quality: 80 } }.freeze
  JACKET_RATIO = 1.21 # width to height; a front is about 0.65

  included do
    has_one_attached :cover_image do |attachable|
      attachable.variant :thumb, **THUMB_VARIANT, preprocessed: true
      attachable.variant :front, **FRONT_VARIANT
      attachable.variant :jacket, **JACKET_VARIANT
    end
  end

  # The small cover, for every list and the pocket app.
  def cover_thumb = cover_image.variant(whole_jacket? ? :front : :thumb)

  # The cover on the book's own page, where a whole jacket is shown whole.
  def cover_whole = cover_image.variant(whole_jacket? ? :jacket : :thumb)

  # From the size Active Storage measures just after a cover is attached;
  # not yet known counts as a front.
  def whole_jacket?
    width, height = cover_image.blob.metadata.values_at("width", "height")
    width.present? && height.present? && width > height * JACKET_RATIO
  end
end
