# An audiobook's narrator, like the cover artist a fact about the edition
# (Jade City's audiobook, 2026-12-20). A plain column beside cover_artist,
# the one path to it, set from the edition's cog.
class AddNarratorToEditions < ActiveRecord::Migration[8.1]
  def change
    add_column :editions, :narrator, :string
  end
end
