# An audiobook narrator's page: the editions in Mark's catalogue they
# read (Mark, 2026-12-20). Narrators are names on editions, not records,
# so — like a cover artist's page — it's keyed by name. Only his own
# catalogue: no source lists narrators' other recordings.
class NarratorsController < ApplicationController
  def show
    @name = params[:name].to_s.squish
    return redirect_to(works_path, alert: "No narrator given.") if @name.blank?

    @editions = Edition.where("lower(narrator) = ?", @name.downcase)
                       .includes({ copies: :sale_item }, :readings, :edition_identifiers, { cover_image_attachment: { blob: :variant_records } },
                                 works: [ :provider_editions, { work_contributors: :contributor } ])
                       .sort_by { |e| [ e.works.first&.title.to_s.downcase, e.publish_date.to_s ] }
  end
end
