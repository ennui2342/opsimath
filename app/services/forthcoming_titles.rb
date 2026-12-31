# A wanted book not out yet follows the title of the provider it came from
# until ISFDB has it (docs/CATALOG.md, "Rules for every provider"): publishers
# rename books, and one wanted under its first title would never match ISFDB's
# record when that comes. After that TitleCleanup keeps it.
#
# Only when it's plain the same book has been renamed: the ISBN it was wanted
# under now has another title, and nothing the provider lists for the book has
# the old one.
class ForthcomingTitles
  def self.run = new.run

  # -> number of books retitled
  def run
    works.count do |work|
      printing = renamed(work) or next false
      Work.transaction do
        TitleCleanup.retitle(work, printing.title, source: printing.provider)
        # Its new name for the book, which for some is made of its title.
        type = Providers.work_id_types.fetch(printing.provider)
        work.work_identifiers.find_or_create_by!(id_type: type, value: printing.provider_work_id) { |i| i.source = "isbn_lookup" } if printing.provider_work_id.present?
      end
      true
    end
  end

  private

  def works
    on_isfdb = WorkIdentifier.where(id_type: "isfdb_title").select(:work_id)
    Work.books.joins(:want).where.not(id: on_isfdb).includes(:want, :editions, :provider_editions, :work_identifiers)
        .select { |w| w.editions.empty? && w.out_on }
  end

  def renamed(work)
    printings = work.provider_editions.select { |e| e.provider == work.field_sources["title"] && e.title.present? }
    return if printings.any? { |e| WorkMatcher.key(e.title) == WorkMatcher.key(work.title) }

    mine = printings.select { |e| work.want.seed_isbns.include?(e.isbn) && !Providers.placeholder?(e.title, e.author_names) }
    mine.first if mine.map { |e| WorkMatcher.key(e.title) }.uniq.one?
  end
end
