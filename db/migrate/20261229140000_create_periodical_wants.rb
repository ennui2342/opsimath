# Collecting a magazine's run, or a range of it (docs/MAGAZINES.md). An
# issue wanted because of it points back, so stopping undoes only those.
class CreatePeriodicalWants < ActiveRecord::Migration[8.1]
  def change
    create_table :periodical_wants do |t|
      t.references :periodical, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.integer :from_value
      t.integer :to_value
      t.timestamps
    end
    add_reference :periodical_issues, :periodical_want, foreign_key: { on_delete: :nullify }
  end
end
