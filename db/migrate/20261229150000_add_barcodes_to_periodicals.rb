# The barcodes a magazine is scanned by (Periodicals::Barcode).
class AddBarcodesToPeriodicals < ActiveRecord::Migration[8.1]
  def change
    add_column :periodicals, :barcodes, :string, array: true, null: false, default: []
  end
end
