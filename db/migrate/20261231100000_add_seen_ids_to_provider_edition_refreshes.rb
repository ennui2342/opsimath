# Every printing a provider has ever listed for a book, not just in its last
# answer: Google answers the same search differently minutes apart, and a
# printing that went and came back was announced as new again
# (docs/CATALOG.md, "Google Books"). Starts from what's stored now and what
# has been announced.
class AddSeenIdsToProviderEditionRefreshes < ActiveRecord::Migration[8.1]
  def up
    add_column :provider_edition_refreshes, :seen_ids, :string, array: true, null: false, default: []
    execute <<~SQL
      UPDATE provider_edition_refreshes r SET seen_ids = s.ids
      FROM (
        SELECT work_id, provider, array_agg(DISTINCT id) AS ids FROM (
          SELECT work_id, provider, provider_id AS id FROM provider_editions
          UNION ALL
          SELECT e.work_id, e.details->>'provider', a.id
          FROM catalogue_events e, jsonb_array_elements_text(e.details->'provider_ids') AS a(id)
          WHERE e.kind = 'new_printings' AND jsonb_typeof(e.details->'provider_ids') = 'array'
        ) known GROUP BY work_id, provider
      ) s
      WHERE s.work_id = r.work_id AND s.provider = r.provider
    SQL
  end

  def down = remove_column(:provider_edition_refreshes, :seen_ids)
end
