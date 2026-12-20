# A review is of the book, not of a reading: one per work, holding the
# book's rating (with or without text), while each reading keeps its own
# rating and notes (docs/DATA_MODEL.md, "Review", 2026-12-20). Prod had
# 197 reviews on 197 works when this ran, so the unique index needs no
# clean-up. reading_id stays in each review's paper_trail versions.
class OneReviewPerWork < ActiveRecord::Migration[8.1]
  def change
    remove_index :reviews, :work_id
    add_index :reviews, :work_id, unique: true
    remove_reference :reviews, :reading, index: true
  end
end
