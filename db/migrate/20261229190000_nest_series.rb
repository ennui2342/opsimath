# Series inside bigger ones, and Mark's own order for one (docs/CATALOG.md,
# "Series pages").
class NestSeries < ActiveRecord::Migration[8.1]
  def change
    change_table :series do |t|
      t.references :parent, foreign_key: { to_table: :series, on_delete: :nullify }
      t.decimal :parent_position # its number in the bigger series, if ISFDB gives one
      t.string :book_order, array: true, null: false, default: [] # SeriesVolumes::Entry#key, first to last
    end
  end
end
