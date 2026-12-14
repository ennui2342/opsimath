# Selling duplicates and replaced copies (docs/SELLING.md): the books for
# sale, their price changes, the settings, and the eBay seller account.
# Comparable eBay listings are EbayListing rows tied to a sale item rather
# than a work.
class CreateSelling < ActiveRecord::Migration[8.1]
  def change
    create_table :sale_items do |t|
      t.string :status, null: false, default: "photographed"
      # The printing, from ISFDB or Open Library, with a snapshot of its details
      t.string :provider
      t.string :provider_id
      t.string :provider_work_id
      t.string :title
      t.string :author
      t.string :publisher
      t.string :publish_date
      t.string :binding
      t.integer :page_count
      t.string :isbn13
      t.string :printing_cover_url
      t.string :cover_artist
      t.references :work, foreign_key: true
      t.references :copy, foreign_key: true
      # What Claude read from the photos, and the other printings it could be
      t.jsonb :reading, null: false, default: {}
      t.jsonb :candidates, null: false, default: []
      # Condition and listing text
      t.string :condition
      t.string :faults, array: true, null: false, default: []
      t.string :value_notes, array: true, null: false, default: []
      t.text :description
      t.string :postage_class
      t.integer :postage_pence
      # Prices in pence
      t.integer :start_price
      t.integer :price
      t.integer :floor_price
      t.boolean :price_held, null: false, default: false
      t.jsonb :pricing, null: false, default: {}
      t.datetime :listed_at
      t.datetime :price_changed_at
      t.datetime :at_floor_since
      # eBay
      t.string :ebay_sku, index: { unique: true }
      t.string :ebay_offer_id
      t.string :ebay_listing_id, index: true
      t.datetime :sold_at
      t.integer :sold_price
      t.string :ebay_order_id
      t.jsonb :ship_to, null: false, default: {}
      t.datetime :posted_at
      t.text :note
      t.timestamps
      t.index :status
    end

    create_table :sale_price_changes do |t|
      t.references :sale_item, null: false, foreign_key: true
      t.integer :price, null: false
      t.string :reason, null: false
      t.timestamps
    end

    change_column_null :ebay_listings, :work_id, true
    add_reference :ebay_listings, :sale_item, foreign_key: true
    add_index :ebay_listings, %i[sale_item_id ebay_item_id], unique: true

    create_table :selling_settings do |t|
      t.integer :large_letter_pence, null: false, default: 200
      t.integer :small_parcel_pence, null: false, default: 350
      t.integer :minimum_pence, null: false, default: 500
      t.integer :cut_percent, null: false, default: 10
      t.integer :cut_every_days, null: false, default: 14
      t.integer :floor_percent, null: false, default: 50
      t.integer :floor_days, null: false, default: 30
      t.string :postcode
      t.string :town
      t.timestamps
    end

    create_table :ebay_accounts do |t|
      t.string :environment, null: false
      t.string :username
      t.text :refresh_token
      t.datetime :refresh_token_expires_at
      t.text :access_token
      t.datetime :access_token_expires_at
      t.jsonb :fulfillment_policy_ids, null: false, default: {}
      t.string :return_policy_id
      t.string :payment_policy_id
      t.string :merchant_location_key
      t.datetime :connected_at
      t.timestamps
      t.index :environment, unique: true
    end
  end
end
