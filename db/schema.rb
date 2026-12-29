# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_29_190000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "api_tokens", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["token_digest"], name: "index_api_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "authority_terms", force: :cascade do |t|
    t.string "vocabulary", null: false
    t.string "preferred_label", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["vocabulary", "preferred_label"], name: "index_authority_terms_on_vocabulary_and_preferred_label", unique: true
  end

  create_table "authority_variants", force: :cascade do |t|
    t.bigint "authority_term_id", null: false
    t.string "vocabulary", null: false
    t.string "label", null: false
    t.string "normalized_label", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["authority_term_id"], name: "index_authority_variants_on_authority_term_id"
    t.index ["vocabulary", "normalized_label"], name: "index_authority_variants_on_vocabulary_and_normalized_label", unique: true
  end

  create_table "awards", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.string "wikidata_id"
  end

  create_table "book_list_entries", force: :cascade do |t|
    t.bigint "book_list_id", null: false
    t.integer "year"
    t.integer "position"
    t.string "status", null: false
    t.string "title", null: false
    t.string "author"
    t.integer "isfdb_title_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["book_list_id"], name: "index_book_list_entries_on_book_list_id"
    t.index ["isfdb_title_id"], name: "index_book_list_entries_on_isfdb_title_id"
  end

  create_table "book_list_wants", force: :cascade do |t|
    t.bigint "book_list_id", null: false
    t.string "scope", default: "winners", null: false
    t.integer "from_year"
    t.integer "excluded_title_ids", default: [], null: false, array: true
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["book_list_id"], name: "index_book_list_wants_on_book_list_id", unique: true
  end

  create_table "book_lists", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.string "short_name", null: false
    t.string "kind", null: false
    t.integer "isfdb_award_category_id"
    t.string "source"
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_book_lists_on_key", unique: true
  end

  create_table "catalogue_events", force: :cascade do |t|
    t.string "origin", null: false
    t.string "kind", null: false
    t.bigint "work_id"
    t.text "summary", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "reported_at"
    t.datetime "created_at", null: false
    t.index ["origin", "reported_at"], name: "index_catalogue_events_on_origin_and_reported_at"
    t.index ["work_id"], name: "index_catalogue_events_on_work_id"
  end

  create_table "collecting_profiles", force: :cascade do |t|
    t.integer "recent_years", default: 5, null: false
    t.integer "favourite_artist_min_owned", default: 5, null: false
    t.string "favourite_artists_always", default: [], null: false, array: true
    t.string "favourite_artists_never", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "buy_new_for_living_authors", default: true, null: false
    t.boolean "exclude_book_clubs", default: true, null: false
  end

  create_table "contributors", force: :cascade do |t|
    t.text "bio"
    t.datetime "created_at", null: false
    t.jsonb "external_ids", default: {}, null: false
    t.jsonb "field_sources", default: {}, null: false
    t.string "name", null: false
    t.string "sort_name"
    t.datetime "updated_at", null: false
    t.string "died_date"
    t.datetime "life_checked_at"
    t.jsonb "isfdb_works"
    t.datetime "isfdb_works_fetched_at"
    t.jsonb "isfdb_names"
  end

  create_table "copies", force: :cascade do |t|
    t.date "acquired_date"
    t.decimal "acquired_price", precision: 10, scale: 2
    t.string "acquired_source"
    t.string "condition"
    t.datetime "created_at", null: false
    t.string "disposition", default: "owned", null: false
    t.bigint "edition_id", null: false
    t.text "inscription"
    t.text "notes"
    t.bigint "storage_location_id"
    t.datetime "updated_at", null: false
    t.index ["edition_id"], name: "index_copies_on_edition_id"
    t.index ["storage_location_id"], name: "index_copies_on_storage_location_id"
  end

  create_table "ebay_accounts", force: :cascade do |t|
    t.string "environment", null: false
    t.string "username"
    t.text "refresh_token"
    t.datetime "refresh_token_expires_at"
    t.text "access_token"
    t.datetime "access_token_expires_at"
    t.jsonb "fulfillment_policy_ids", default: {}, null: false
    t.string "return_policy_id"
    t.string "payment_policy_id"
    t.string "merchant_location_key"
    t.datetime "connected_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["environment"], name: "index_ebay_accounts_on_environment", unique: true
  end

  create_table "ebay_listings", force: :cascade do |t|
    t.bigint "wishlist_item_id"
    t.string "ebay_item_id", null: false
    t.string "title", null: false
    t.string "url"
    t.string "image_url"
    t.integer "price"
    t.integer "current_bid"
    t.integer "shipping"
    t.string "shipping_type"
    t.string "original_currency"
    t.string "condition"
    t.string "buying_options", default: [], null: false, array: true
    t.datetime "auction_ends_at"
    t.integer "bid_count"
    t.string "seller_country"
    t.string "found_by", null: false
    t.bigint "matched_pub_ids", default: [], null: false, array: true
    t.string "identified_by"
    t.jsonb "cover_scores", default: {}, null: false
    t.datetime "first_seen_at", null: false
    t.datetime "last_seen_at", null: false
    t.datetime "ended_at"
    t.datetime "notified_at"
    t.string "status", default: "new", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id"
    t.string "seller"
    t.integer "seller_feedback_score"
    t.string "seller_feedback_percentage"
    t.bigint "sale_item_id"
    t.bigint "periodical_id"
    t.bigint "periodical_issue_ids", default: [], null: false, array: true
    t.boolean "lot", default: false, null: false
    t.integer "copies"
    t.text "detail"
    t.index ["periodical_id", "ebay_item_id"], name: "index_ebay_listings_on_periodical_id_and_ebay_item_id", unique: true
    t.index ["sale_item_id", "ebay_item_id"], name: "index_ebay_listings_on_sale_item_id_and_ebay_item_id", unique: true
    t.index ["sale_item_id"], name: "index_ebay_listings_on_sale_item_id"
    t.index ["wishlist_item_id", "ebay_item_id"], name: "index_ebay_listings_on_wishlist_item_id_and_ebay_item_id", unique: true
    t.index ["work_id", "ebay_item_id"], name: "index_ebay_listings_on_work_id_and_ebay_item_id", unique: true
  end

  create_table "edition_contents", force: :cascade do |t|
    t.string "billing"
    t.datetime "created_at", null: false
    t.integer "display_order"
    t.bigint "edition_id", null: false
    t.integer "page_start"
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["edition_id"], name: "index_edition_contents_on_edition_id"
    t.index ["work_id"], name: "index_edition_contents_on_work_id"
  end

  create_table "edition_contributors", force: :cascade do |t|
    t.bigint "contributor_id", null: false
    t.datetime "created_at", null: false
    t.string "credited_as"
    t.integer "display_order"
    t.bigint "edition_id", null: false
    t.string "role", null: false
    t.datetime "updated_at", null: false
    t.index ["contributor_id"], name: "index_edition_contributors_on_contributor_id"
    t.index ["edition_id", "contributor_id", "role"], name: "index_edition_contributors_on_edition_contributor_role", unique: true
    t.index ["edition_id"], name: "index_edition_contributors_on_edition_id"
  end

  create_table "edition_identifiers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "edition_id", null: false
    t.string "id_type"
    t.string "notes"
    t.datetime "updated_at", null: false
    t.string "value"
    t.index ["edition_id"], name: "index_edition_identifiers_on_edition_id"
  end

  create_table "editions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "duration_seconds"
    t.string "edition_name"
    t.jsonb "field_sources", default: {}, null: false
    t.string "format"
    t.string "format_detail"
    t.string "imprint"
    t.string "language"
    t.integer "page_count"
    t.string "printing"
    t.string "publisher"
    t.datetime "updated_at", null: false
    t.bigint "variant_of_edition_id"
    t.string "publish_date"
    t.string "cover_artist"
    t.string "narrator"
    t.index ["variant_of_edition_id"], name: "index_editions_on_variant_of_edition_id"
  end

  create_table "enrichment_records", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "entity_id", null: false
    t.string "entity_type", null: false
    t.string "external_id", null: false
    t.datetime "fetched_at", null: false
    t.string "provider", null: false
    t.jsonb "raw_payload", default: {}, null: false
    t.datetime "updated_at", null: false
    t.jsonb "fields", default: {}, null: false
    t.index ["entity_type", "entity_id", "provider"], name: "index_enrichment_records_on_entity_and_provider", unique: true
  end

  create_table "genres", force: :cascade do |t|
    t.string "bisac_code"
    t.datetime "created_at", null: false
    t.string "name"
    t.string "thema_code"
    t.datetime "updated_at", null: false
  end

  create_table "goodreads_sync_states", force: :cascade do |t|
    t.string "goodreads_book_id", null: false
    t.string "shelf", null: false
    t.jsonb "last_synced_payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["goodreads_book_id", "shelf"], name: "index_goodreads_sync_states_on_goodreads_book_id_and_shelf", unique: true
  end

  create_table "job_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "entity_id", null: false
    t.string "entity_type", null: false
    t.text "message"
    t.string "run_id", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.index ["entity_type", "entity_id"], name: "index_job_items_on_entity"
    t.index ["run_id"], name: "index_job_items_on_run_id"
  end

  create_table "line_wants", force: :cascade do |t|
    t.integer "pub_series_id", null: false
    t.string "name"
    t.integer "excluded_pub_ids", default: [], null: false, array: true
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["pub_series_id"], name: "index_line_wants_on_pub_series_id", unique: true
  end

  create_table "mobile_snapshots", force: :cascade do |t|
    t.integer "version", default: 0, null: false
    t.datetime "generated_at"
    t.bigint "byte_size"
    t.integer "entry_count"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "mobile_thumbs", id: false, force: :cascade do |t|
    t.string "blob_key", null: false
    t.binary "data", null: false
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.index ["blob_key"], name: "index_mobile_thumbs_on_blob_key", unique: true
  end

  create_table "pending_decisions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "resolved_at"
    t.string "run_id"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_pending_decisions_on_status"
  end

  create_table "periodical_issues", force: :cascade do |t|
    t.bigint "periodical_id", null: false
    t.bigint "work_id"
    t.string "number"
    t.string "volume"
    t.string "volume_number"
    t.string "label"
    t.string "title", null: false
    t.string "date"
    t.boolean "paper", default: true, null: false
    t.jsonb "printings", default: [], null: false
    t.jsonb "field_sources", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "wish"
    t.bigint "periodical_want_id"
    t.index ["periodical_id", "date"], name: "index_periodical_issues_on_periodical_id_and_date"
    t.index ["periodical_id"], name: "index_periodical_issues_on_periodical_id"
    t.index ["periodical_want_id"], name: "index_periodical_issues_on_periodical_want_id"
    t.index ["printings"], name: "index_periodical_issues_on_printings", opclass: :jsonb_path_ops, using: :gin
    t.index ["work_id"], name: "index_periodical_issues_on_work_id", unique: true
  end

  create_table "periodical_wants", force: :cascade do |t|
    t.bigint "periodical_id", null: false
    t.integer "from_value"
    t.integer "to_value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["periodical_id"], name: "index_periodical_wants_on_periodical_id", unique: true
  end

  create_table "periodicals", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "issns", default: [], null: false, array: true
    t.integer "isfdb_series_ids", default: [], null: false, array: true
    t.bigint "related_periodical_id"
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "barcodes", default: [], null: false, array: true
    t.integer "target_price"
    t.index ["related_periodical_id"], name: "index_periodicals_on_related_periodical_id"
    t.index ["slug"], name: "index_periodicals_on_slug", unique: true
  end

  create_table "provider_edition_refreshes", force: :cascade do |t|
    t.bigint "work_id", null: false
    t.string "provider", null: false
    t.datetime "refreshed_at", null: false
    t.string "queried_isbns", default: [], null: false, array: true
    t.index ["work_id", "provider"], name: "index_provider_edition_refreshes_on_work_id_and_provider", unique: true
  end

  create_table "provider_editions", force: :cascade do |t|
    t.bigint "work_id", null: false
    t.string "provider", null: false
    t.string "provider_id", null: false
    t.string "isbn13"
    t.string "isbn10"
    t.string "title"
    t.string "publisher"
    t.string "binding"
    t.string "publish_date"
    t.string "language"
    t.integer "page_count"
    t.string "cover_url"
    t.string "cover_artist"
    t.string "cover_group"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "pub_series_id"
    t.string "pub_series_name"
    t.string "pub_series_num"
    t.integer "series_id"
    t.string "series_name"
    t.decimal "series_num"
    t.string "author_names", default: [], null: false, array: true
    t.integer "author_ids", default: [], null: false, array: true
    t.string "provider_work_id"
    t.index ["isbn13"], name: "index_provider_editions_on_isbn13"
    t.index ["pub_series_id"], name: "index_provider_editions_on_pub_series_id"
    t.index ["work_id", "provider", "provider_id"], name: "idx_on_work_id_provider_provider_id_93ac77baa6", unique: true
  end

  create_table "reading_goals", force: :cascade do |t|
    t.integer "year", null: false
    t.integer "target", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["year"], name: "index_reading_goals_on_year", unique: true
  end

  create_table "readings", force: :cascade do |t|
    t.bigint "copy_id"
    t.datetime "created_at", null: false
    t.date "date_finished"
    t.date "date_started"
    t.string "dnf_reason"
    t.bigint "edition_id", null: false
    t.text "private_notes"
    t.decimal "rating", precision: 3, scale: 1
    t.string "source"
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["copy_id"], name: "index_readings_on_copy_id"
    t.index ["edition_id"], name: "index_readings_on_edition_id"
    t.index ["work_id"], name: "index_readings_on_work_id"
  end

  create_table "recommendation_dismissals", force: :cascade do |t|
    t.bigint "work_id", null: false
    t.datetime "until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["work_id"], name: "index_recommendation_dismissals_on_work_id", unique: true
  end

  create_table "recommendation_shows", force: :cascade do |t|
    t.bigint "work_id", null: false
    t.string "reason", null: false
    t.date "shown_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["work_id", "shown_on"], name: "index_recommendation_shows_on_work_id_and_shown_on", unique: true
    t.index ["work_id"], name: "index_recommendation_shows_on_work_id"
  end

  create_table "reviews", force: :cascade do |t|
    t.jsonb "channels", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "published_at"
    t.decimal "rating", precision: 3, scale: 1
    t.string "status", default: "draft", null: false
    t.text "text"
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["work_id"], name: "index_reviews_on_work_id", unique: true
  end

  create_table "sale_items", force: :cascade do |t|
    t.string "status", default: "photographed", null: false
    t.string "provider"
    t.string "provider_id"
    t.string "provider_work_id"
    t.string "title"
    t.string "author"
    t.string "publisher"
    t.string "publish_date"
    t.string "binding"
    t.integer "page_count"
    t.string "isbn13"
    t.string "printing_cover_url"
    t.string "cover_artist"
    t.bigint "work_id"
    t.bigint "copy_id"
    t.jsonb "reading", default: {}, null: false
    t.jsonb "candidates", default: [], null: false
    t.string "condition"
    t.string "faults", default: [], null: false, array: true
    t.string "value_notes", default: [], null: false, array: true
    t.text "description"
    t.string "postage_class"
    t.integer "postage_pence"
    t.integer "start_price"
    t.integer "price"
    t.integer "floor_price"
    t.boolean "price_held", default: false, null: false
    t.jsonb "pricing", default: {}, null: false
    t.datetime "listed_at"
    t.datetime "price_changed_at"
    t.datetime "at_floor_since"
    t.string "ebay_sku"
    t.string "ebay_offer_id"
    t.string "ebay_listing_id"
    t.datetime "sold_at"
    t.integer "sold_price"
    t.string "ebay_order_id"
    t.jsonb "ship_to", default: {}, null: false
    t.datetime "posted_at"
    t.text "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "catalogue_link", default: {}, null: false
    t.string "condition_step"
    t.text "condition_reason"
    t.datetime "reassessing_since"
    t.index ["copy_id"], name: "index_sale_items_on_copy_id"
    t.index ["ebay_listing_id"], name: "index_sale_items_on_ebay_listing_id"
    t.index ["ebay_sku"], name: "index_sale_items_on_ebay_sku", unique: true
    t.index ["status"], name: "index_sale_items_on_status"
    t.index ["work_id"], name: "index_sale_items_on_work_id"
  end

  create_table "sale_price_changes", force: :cascade do |t|
    t.bigint "sale_item_id", null: false
    t.integer "price", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["sale_item_id"], name: "index_sale_price_changes_on_sale_item_id"
  end

  create_table "selling_settings", force: :cascade do |t|
    t.integer "large_letter_pence", default: 200, null: false
    t.integer "small_parcel_pence", default: 350, null: false
    t.integer "minimum_pence", default: 500, null: false
    t.integer "cut_percent", default: 10, null: false
    t.integer "cut_every_days", default: 14, null: false
    t.integer "floor_percent", default: 50, null: false
    t.integer "floor_days", default: 30, null: false
    t.string "postcode"
    t.string "town"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "series", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.jsonb "field_sources", default: {}, null: false
    t.string "name", null: false
    t.string "status", default: "ongoing", null: false
    t.integer "total_count"
    t.datetime "updated_at", null: false
    t.integer "isfdb_series_id"
    t.bigint "parent_id"
    t.decimal "parent_position"
    t.string "book_order", default: [], null: false, array: true
    t.index ["isfdb_series_id"], name: "index_series_on_isfdb_series_id", unique: true
    t.index ["parent_id"], name: "index_series_on_parent_id"
  end

  create_table "series_arcs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.decimal "position"
    t.bigint "series_id", null: false
    t.datetime "updated_at", null: false
    t.index ["series_id"], name: "index_series_arcs_on_series_id"
  end

  create_table "series_wants", force: :cascade do |t|
    t.bigint "series_id", null: false
    t.integer "excluded_title_ids", default: [], null: false, array: true
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["series_id"], name: "index_series_wants_on_series_id", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "storage_locations", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "parent_location_id"
    t.datetime "updated_at", null: false
    t.index ["parent_location_id"], name: "index_storage_locations_on_parent_location_id"
  end

  create_table "subjects", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ddc_code"
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_subjects_on_name", unique: true
  end

  create_table "tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.datetime "updated_at", null: false
  end

  create_table "upc_prefixes", force: :cascade do |t|
    t.string "manufacturer", null: false
    t.string "candidates", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "known_prefixes", default: [], null: false, array: true
    t.index ["manufacturer"], name: "index_upc_prefixes_on_manufacturer", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  create_table "versions", force: :cascade do |t|
    t.datetime "created_at"
    t.string "event", null: false
    t.bigint "item_id", null: false
    t.string "item_type", null: false
    t.text "object"
    t.string "whodunnit"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  create_table "wants", force: :cascade do |t|
    t.bigint "work_id", null: false
    t.integer "priority"
    t.text "notes"
    t.integer "target_price"
    t.bigint "printing_override_ids", array: true
    t.boolean "buy_new_override"
    t.string "seed_isbns", default: [], null: false, array: true
    t.string "cover_url"
    t.jsonb "external_ids", default: {}, null: false
    t.string "cover_groups_digest"
    t.bigint "legacy_wishlist_item_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "line_want_id"
    t.bigint "series_want_id"
    t.bigint "book_list_want_id"
    t.index ["book_list_want_id"], name: "index_wants_on_book_list_want_id"
    t.index ["legacy_wishlist_item_id"], name: "index_wants_on_legacy_wishlist_item_id", unique: true
    t.index ["line_want_id"], name: "index_wants_on_line_want_id"
    t.index ["series_want_id"], name: "index_wants_on_series_want_id"
    t.index ["work_id"], name: "index_wants_on_work_id", unique: true
  end

  create_table "wishlist_items", force: :cascade do |t|
    t.string "author_name"
    t.string "cover_url"
    t.datetime "created_at", null: false
    t.jsonb "external_ids", default: {}, null: false
    t.text "notes"
    t.integer "priority"
    t.bigint "series_id"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id"
    t.integer "target_price"
    t.bigint "printing_override_ids", array: true
    t.datetime "printings_refreshed_at"
    t.boolean "buy_new_override"
    t.bigint "author_isfdb_id"
    t.string "author_died_date"
    t.datetime "author_checked_at"
    t.string "cover_groups_digest"
    t.index ["series_id"], name: "index_wishlist_items_on_series_id"
    t.index ["work_id"], name: "index_wishlist_items_on_work_id"
  end

  create_table "wishlist_printings", force: :cascade do |t|
    t.bigint "wishlist_item_id", null: false
    t.bigint "isfdb_pub_id", null: false
    t.string "isbn13"
    t.string "isbn10"
    t.string "publisher"
    t.string "binding", null: false
    t.string "publish_date"
    t.string "cover_artist"
    t.string "cover_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "cover_group"
    t.index ["wishlist_item_id", "isfdb_pub_id"], name: "index_wishlist_printings_on_wishlist_item_id_and_isfdb_pub_id", unique: true
  end

  create_table "work_alternate_titles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "note"
    t.string "title"
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["work_id"], name: "index_work_alternate_titles_on_work_id"
  end

  create_table "work_awards", force: :cascade do |t|
    t.bigint "award_id", null: false
    t.datetime "created_at", null: false
    t.string "status", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.integer "year"
    t.index ["award_id"], name: "index_work_awards_on_award_id"
    t.index ["work_id"], name: "index_work_awards_on_work_id"
  end

  create_table "work_contributors", force: :cascade do |t|
    t.bigint "contributor_id", null: false
    t.datetime "created_at", null: false
    t.string "credited_as"
    t.integer "display_order"
    t.string "role"
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["contributor_id"], name: "index_work_contributors_on_contributor_id"
    t.index ["work_id"], name: "index_work_contributors_on_work_id"
  end

  create_table "work_genres", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "genre_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["genre_id"], name: "index_work_genres_on_genre_id"
    t.index ["work_id"], name: "index_work_genres_on_work_id"
  end

  create_table "work_identifiers", force: :cascade do |t|
    t.bigint "work_id", null: false
    t.string "id_type", null: false
    t.string "value", null: false
    t.string "source"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["id_type", "value"], name: "index_work_identifiers_on_id_type_and_value"
    t.index ["work_id", "id_type", "value"], name: "index_work_identifiers_on_work_id_and_id_type_and_value", unique: true
  end

  create_table "work_series", force: :cascade do |t|
    t.bigint "arc_id"
    t.datetime "created_at", null: false
    t.decimal "position"
    t.bigint "series_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["arc_id"], name: "index_work_series_on_arc_id"
    t.index ["series_id"], name: "index_work_series_on_series_id"
    t.index ["work_id"], name: "index_work_series_on_work_id"
  end

  create_table "work_subjects", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "subject_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["subject_id"], name: "index_work_subjects_on_subject_id"
    t.index ["work_id", "subject_id"], name: "index_work_subjects_on_work_id_and_subject_id", unique: true
    t.index ["work_id"], name: "index_work_subjects_on_work_id"
  end

  create_table "work_tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "tag_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "work_id", null: false
    t.index ["tag_id"], name: "index_work_tags_on_tag_id"
    t.index ["work_id"], name: "index_work_tags_on_work_id"
  end

  create_table "works", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.jsonb "field_sources", default: {}, null: false
    t.string "literary_form", null: false
    t.text "notes"
    t.string "original_language"
    t.integer "original_publication_year"
    t.string "subtitle"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "isfdb_main_title"
    t.string "isfdb_variant_titles", default: [], null: false, array: true
    t.datetime "isfdb_titles_checked_at"
    t.index ["title"], name: "index_works_on_title"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "api_tokens", "users"
  add_foreign_key "authority_variants", "authority_terms"
  add_foreign_key "book_list_entries", "book_lists"
  add_foreign_key "book_list_wants", "book_lists"
  add_foreign_key "catalogue_events", "works", on_delete: :nullify
  add_foreign_key "copies", "editions"
  add_foreign_key "copies", "storage_locations"
  add_foreign_key "ebay_listings", "periodicals", on_delete: :cascade
  add_foreign_key "ebay_listings", "sale_items"
  add_foreign_key "ebay_listings", "works", on_delete: :cascade
  add_foreign_key "edition_contents", "editions"
  add_foreign_key "edition_contents", "works"
  add_foreign_key "edition_contributors", "contributors"
  add_foreign_key "edition_contributors", "editions"
  add_foreign_key "edition_identifiers", "editions"
  add_foreign_key "editions", "editions", column: "variant_of_edition_id"
  add_foreign_key "periodical_issues", "periodical_wants", on_delete: :nullify
  add_foreign_key "periodical_issues", "periodicals"
  add_foreign_key "periodical_issues", "works", on_delete: :nullify
  add_foreign_key "periodical_wants", "periodicals", on_delete: :cascade
  add_foreign_key "periodicals", "periodicals", column: "related_periodical_id", on_delete: :nullify
  add_foreign_key "provider_edition_refreshes", "works", on_delete: :cascade
  add_foreign_key "provider_editions", "works", on_delete: :cascade
  add_foreign_key "readings", "copies"
  add_foreign_key "readings", "editions"
  add_foreign_key "readings", "works"
  add_foreign_key "recommendation_dismissals", "works", on_delete: :cascade
  add_foreign_key "recommendation_shows", "works", on_delete: :cascade
  add_foreign_key "reviews", "works"
  add_foreign_key "sale_items", "copies"
  add_foreign_key "sale_items", "works"
  add_foreign_key "sale_price_changes", "sale_items"
  add_foreign_key "series", "series", column: "parent_id", on_delete: :nullify
  add_foreign_key "series_arcs", "series"
  add_foreign_key "series_wants", "series", on_delete: :cascade
  add_foreign_key "sessions", "users"
  add_foreign_key "storage_locations", "storage_locations", column: "parent_location_id"
  add_foreign_key "wants", "book_list_wants"
  add_foreign_key "wants", "line_wants", on_delete: :nullify
  add_foreign_key "wants", "series_wants", on_delete: :nullify
  add_foreign_key "wants", "works", on_delete: :cascade
  add_foreign_key "wishlist_items", "series"
  add_foreign_key "wishlist_items", "works"
  add_foreign_key "wishlist_printings", "wishlist_items"
  add_foreign_key "work_alternate_titles", "works"
  add_foreign_key "work_awards", "awards"
  add_foreign_key "work_awards", "works"
  add_foreign_key "work_contributors", "contributors"
  add_foreign_key "work_contributors", "works"
  add_foreign_key "work_genres", "genres"
  add_foreign_key "work_genres", "works"
  add_foreign_key "work_identifiers", "works", on_delete: :cascade
  add_foreign_key "work_series", "series"
  add_foreign_key "work_series", "series_arcs", column: "arc_id"
  add_foreign_key "work_series", "works"
  add_foreign_key "work_subjects", "subjects"
  add_foreign_key "work_subjects", "works"
  add_foreign_key "work_tags", "tags"
  add_foreign_key "work_tags", "works"
end
