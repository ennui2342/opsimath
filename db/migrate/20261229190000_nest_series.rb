# Series inside bigger ones (docs/CATALOG.md, "Series in bigger ones").
class NestSeries < ActiveRecord::Migration[8.1]
  def change
    change_table :series do |t|
      t.references :parent, foreign_key: { to_table: :series, on_delete: :nullify }
      t.decimal :parent_position # its number in the bigger series, if ISFDB gives one
    end
  end
end
