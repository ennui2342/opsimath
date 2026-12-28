# Covers for magazine issues just put on file, from the images already held:
# a hundred ticked at once would hold the page up for a minute. One we don't
# have yet comes with the nightly refresh (AnchoredRefresh).
class PeriodicalCoversJob < ApplicationJob
  queue_as :default

  def perform(edition_ids)
    Edition.where(id: edition_ids).includes(:edition_identifiers, works: :provider_editions).find_each do |edition|
      next if edition.cover_image.attached?

      pub = edition.edition_identifiers.find { |i| i.id_type == "isfdb" }&.value
      url = edition.works.first&.provider_editions&.find { |p| p.provider_id == pub }&.cover_url
      data = HasCoverImage.fetch_image(url) or next
      edition.cover_image.attach(**data)
      edition.update!(field_sources: edition.field_sources.merge("cover_image" => "isfdb"))
    end
  end
end
