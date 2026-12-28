module Periodicals
  # Works already in the catalogue as books that are issues of a magazine:
  # by the ISFDB publication an edition is, else by a title that gives the
  # magazine's name and an issue's number ("Interzone #282"). Mark confirms
  # them on the magazine's page.
  class OnFile
    Match = Struct.new(:issue, :work, keyword_init: true)

    def self.find(periodical) = new(periodical).find

    def initialize(periodical)
      @periodical = periodical
      @issues = periodical.issues.where(work_id: nil).to_a
    end

    def find
      by_publication = @issues.flat_map { |i| i.publication_ids.map { |id| [ id.to_s, i ] } }.to_h
      linked = EditionIdentifier.where(id_type: "isfdb", value: by_publication.keys).includes(edition: :works)
                                .flat_map { |id| id.edition.works.map { |w| Match.new(issue: by_publication[id.value], work: w) } }
      (linked + by_title).reject { |m| m.work.periodical_issue }.uniq(&:work).uniq(&:issue).sort_by { |m| m.issue.date.to_s }
    end

    private

    def by_title
      numbered = @issues.select(&:number).group_by(&:number).select { |_, same| same.one? }.transform_values(&:first)
      return [] if numbered.empty?

      name = TitleWords.fold(@periodical.name)
      Work.books.where("title ILIKE ?", "%#{Work.sanitize_sql_like(@periodical.name.split.first)}%").includes(:periodical_issue).filter_map do |work|
        next unless " #{TitleWords.fold(work.title)} ".include?(" #{name} ")

        number = work.title[/(?:#|\bissue\s+|\bno\.?\s*)(\d{1,4})\b/i, 1] or next
        Match.new(issue: numbered[number], work:) if numbered[number]
      end
    end
  end
end
