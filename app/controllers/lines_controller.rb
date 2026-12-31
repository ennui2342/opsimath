# A publisher's line (ISFDB publication series) — every number, and which
# Mark has — and collecting it (LineWant). Linked from an edition's line on
# the book page.
class LinesController < ApplicationController
  def show
    @line = PublicationLine.find(params[:id])
    @line_want = LineWant.find_by(pub_series_id: @line.id)
  end

  # "Want it": one number, in this line's printing, without collecting the line.
  def want_entry
    line = PublicationLine.find(params[:id])
    entry = line.entries.find { |e| e.pub_ids.intersect?(pub_ids) }
    return redirect_to(line_path(line.id), alert: "That book isn't in this line on ISFDB.") unless entry && (entry.work || entry.title_id)

    LineWants::Sync.want_entry(entry, line)
    redirect_to line_path(line.id), notice: "“#{entry.title}” is on your wishlist, in this line's printing."
  end

  def collect
    line_want = LineWant.find_or_create_by!(pub_series_id: Integer(params[:id]))
    LineWantsJob.perform_later(line_want.id)
    CatalogueEvent.record(kind: "line_collecting", summary: "Collecting the line #{line_want.name || "ISFDB line #{line_want.pub_series_id}"}")
    redirect_to line_path(params[:id]), notice: "Collecting this line — its missing numbers are being added to your wants."
  end

  def stop
    LineWant.find_by(pub_series_id: Integer(params[:id]))&.stop!
    redirect_to line_path(params[:id]), notice: "Stopped collecting this line; the wants it added are gone."
  end

  # "Not this one": the number stays out, and a want the line made for it goes.
  def exclude
    line_want = LineWant.find_by!(pub_series_id: Integer(params[:id]))
    ids = pub_ids
    line_want.update!(excluded_pub_ids: line_want.excluded_pub_ids | ids)
    line_want.wants.select { |w| Array(w.printing_override_ids).intersect?(ids) }.each do |w|
      rest = w.printing_override_ids - ids
      rest.empty? ? w.retire! : w.update!(printing_override_ids: rest)
    end
    redirect_to line_path(params[:id])
  end

  def include
    line_want = LineWant.find_by!(pub_series_id: Integer(params[:id]))
    line_want.update!(excluded_pub_ids: line_want.excluded_pub_ids - pub_ids)
    LineWantsJob.perform_later(line_want.id)
    redirect_to line_path(params[:id])
  end

  private

  # The book's printings in the line ("1,2"), or one printing.
  def pub_ids = params[:pub_ids].to_s.split(",").filter_map { |id| Integer(id, exception: false) }.presence || [ Integer(params[:pub_id]) ]
end
