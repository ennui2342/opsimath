# Whether a book is in the catalogue already, by its title and an author's
# surname: for Add a book's results, and a book read from photographs
# (Selling::Identify). Titles are compared as everywhere (WorkMatcher), over
# every book by someone of that surname. Until 2027-01-02 each of the two
# first asked the database for titles starting with (or holding) the first
# word as folded, which 110 books' own titles didn't: "Vulcan's Hammer" is
# "vulcans hammer" folded, and "Six Wakes" is "6 wakes".
#
# Reads the names once, so one is made for a search and not kept.
class CatalogueTitles
  # -> the Work, or nil. The title in full first, then the same up to the
  # colon, when they aren't two volumes ("Luna: New Moon", "Luna: Wolf Moon").
  def find(title, surname)
    return if WorkMatcher.key(WorkMatcher.short(title)).blank? || surname.blank?

    books = by_surname.fetch(surname, [])
    id, = books.find { |_, t| WorkMatcher.key(t) == WorkMatcher.key(title) } || books.find { |_, t| WorkMatcher.same_volume?(t, title) }
    id && Work.find_by(id:)
  end

  private

  # {surname => [[work id, title]]}, a book's authors before its other
  # contributors (an anthology's editor).
  def by_surname
    @by_surname ||= WorkContributor.joins(:work, :contributor).order(Arel.sql("work_contributors.role <> 'author'"), :work_id)
                                   .pluck("contributors.name", :work_id, "works.title")
                                   .group_by { |name, *| WorkMatcher.surname(name) }.transform_values { |rows| rows.map { |r| r.drop(1) } }
  end
end
