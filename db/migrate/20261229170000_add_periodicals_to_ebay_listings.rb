# Magazines on eBay (docs/MAGAZINES.md, "Bargain hunting"): a listing of a
# magazine names the issues it's selling, and what Mark will pay for one.
class AddPeriodicalsToEbayListings < ActiveRecord::Migration[8.1]
  def change
    change_table :ebay_listings do |t|
      t.references :periodical, foreign_key: { on_delete: :cascade }, index: false
      t.bigint :periodical_issue_ids, array: true, null: false, default: []
      t.boolean :lot, null: false, default: false
      t.integer :copies # in a lot, if it says
      t.text :detail # a lot's description, read when its title doesn't say which issues
      t.index [ :periodical_id, :ebay_item_id ], unique: true
    end
    add_column :periodicals, :target_price, :integer # pence, an issue, delivered
  end
end
