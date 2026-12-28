# Magazines (docs/MAGAZINES.md): a magazine, and every issue ISFDB knows of
# it, on file or not, so that the gaps are a query.
class CreatePeriodicals < ActiveRecord::Migration[8.1]
  def change
    create_table :periodicals do |t|
      t.string :name, null: false
      t.string :slug, null: false, index: { unique: true }
      t.string :issns, array: true, null: false, default: []
      # Several when it changed its name: Astounding Stories, Astounding / Analog, Analog
      t.integer :isfdb_series_ids, array: true, null: false, default: []
      # A UK edition's original
      t.references :related_periodical, foreign_key: { to_table: :periodicals, on_delete: :nullify }
      t.datetime :synced_at
      t.timestamps
    end

    create_table :periodical_issues do |t|
      t.references :periodical, null: false, foreign_key: true
      # Empty until the issue is owned or wanted
      t.references :work, foreign_key: { on_delete: :nullify }, index: { unique: true }
      t.string :number
      t.string :volume
      t.string :volume_number
      t.string :label
      t.string :title, null: false
      t.string :date
      # Has a paper printing: an issue that never had one is no gap
      t.boolean :paper, null: false, default: true
      # Its ISFDB publications, as isfdb-adapter gives them but for the note
      t.jsonb :printings, null: false, default: []
      t.jsonb :field_sources, null: false, default: {}
      t.timestamps
      t.index [ :periodical_id, :date ]
      t.index :printings, using: :gin, opclass: :jsonb_path_ops
    end
  end
end
