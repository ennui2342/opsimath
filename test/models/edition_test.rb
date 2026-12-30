require "test_helper"

class EditionTest < ActiveSupport::TestCase
  # 1x1 PNG.
  PNG_BYTES = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")

  test "declares a :thumb cover variant that processes to WebP" do
    edition = Edition.create!
    edition.cover_image.attach(io: StringIO.new(PNG_BYTES), filename: "cover.png", content_type: "image/png")

    processed = edition.cover_image.variant(:thumb).processed
    assert_equal "image/webp", processed.image.blob.content_type
  end

  # A jacket opened flat: a black back, a white front.
  test "a whole jacket's thumb is its front, the right-hand side; its book's page has it whole" do
    require "vips"
    jacket = Vips::Image.black(300, 456).join(Vips::Image.black(300, 456).invert, :horizontal).copy(interpretation: :b_w)
    edition = Edition.create!
    edition.cover_image.attach(io: StringIO.new(jacket.write_to_buffer(".png")), filename: "j.png", content_type: "image/png")
    edition.cover_image.blob.analyze

    front = Vips::Image.new_from_buffer(edition.cover_thumb.processed.download, "")
    assert_equal [ 120, 180 ], [ front.width, front.height ]
    assert_operator front.avg, :>, 220 # all but the spine is the front
    whole = Vips::Image.new_from_buffer(edition.cover_whole.processed.download, "")
    assert_operator whole.width, :>, whole.height
  end

  test "an ordinary cover's thumb is all of it" do
    require "vips"
    edition = Edition.create!
    edition.cover_image.attach(io: StringIO.new(Vips::Image.black(300, 480).write_to_buffer(".png")), filename: "c.png", content_type: "image/png")
    edition.cover_image.blob.analyze

    assert_equal edition.cover_image.variant(:thumb).processed.key, edition.cover_thumb.processed.key
    assert_equal edition.cover_image.variant(:thumb).processed.key, edition.cover_whole.processed.key
  end

  test "backfill_isbn_pair! derives the missing half of the ISBN pair" do
    edition = Edition.create!
    edition.edition_identifiers.create!(id_type: "isbn10", value: "0441569595")

    edition.backfill_isbn_pair!

    assert_equal "9780441569595", edition.edition_identifiers.find_by(id_type: "isbn13").value
  end

  test "backfill_isbn_pair! is a no-op when both are present or neither is derivable" do
    both = Edition.create!
    both.edition_identifiers.create!(id_type: "isbn10", value: "0441569595")
    both.edition_identifiers.create!(id_type: "isbn13", value: "9999999999999")
    assert_no_difference -> { both.edition_identifiers.count } do
      both.backfill_isbn_pair!
    end

    none = Edition.create!
    none.edition_identifiers.create!(id_type: "goodreads", value: "123")
    assert_no_difference -> { none.edition_identifiers.count } do
      none.backfill_isbn_pair!
    end
  end
end
