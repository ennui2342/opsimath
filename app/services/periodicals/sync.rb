module Periodicals
  # Every magazine's issues from ISFDB, nightly (docs/MAGAZINES.md): new
  # ones added, printings and details kept up to date. An issue is known
  # from one night to the next by its ISFDB publications, so a corrected
  # number or date doesn't make a new one. What Mark set himself stays.
  class Sync
    class Failed < StandardError; end

    OVERDUE = 3.days
    FIELDS = %i[number volume volume_number label title date].freeze
    # Fewer publications than this share of last time's is a fault at the
    # other end, not ISFDB losing half a magazine.
    PLAUSIBLE = 0.5

    def self.run(...) = new(...).run

    # Said in the morning digest's channel when a magazine hasn't been
    # brought up to date lately, including when the job never ran.
    def self.warn_if_overdue
      late = Periodical.where("COALESCE(synced_at, created_at) < ?", OVERDUE.ago).order(:name).pluck(:name)
      return if late.empty?

      Notifications.notify(Notifications::Event.new(kind: :periodicals, level: :warn, title: "Magazine issues aren't being updated", fields: {},
        description: "Not brought up to date from ISFDB for #{OVERDUE.in_days.to_i} days: #{late.to_sentence}. New issues won't show until PeriodicalSyncJob works."))
    end

    def initialize(periodicals = Periodical.order(:id), client: Isfdb::Client.new)
      @periodicals = periodicals
      @client = client
    end

    # -> number of new issues. Raises at the end if a magazine failed, so
    # the job fails where failures are watched, with the others done.
    def run
      problems = []
      added = @periodicals.to_a.sum do |periodical|
        sync(periodical)
      rescue StandardError => e
        problems << "#{periodical.name}: #{e.message}"
        0
      end
      raise Failed, problems.join("; ") if problems.any?

      added
    end

    private

    def sync(periodical)
      return 0 if periodical.isfdb_series_ids.empty?

      publications = periodical.isfdb_series_ids.flat_map do |id|
        found = @client.magazine_issues(id) or raise Failed, "ISFDB has no magazine #{id}"
        found["publications"]
      end.uniq { |p| p["id"] }
      issues = periodical.issues.includes(:work).to_a
      known = issues.sum { |i| i.printings.size }
      raise Failed, "only #{publications.size} publications, #{known} last time" if publications.size < known * PLAUSIBLE

      Periodical.transaction do
        left = issues.dup
        added = Issues.group(publications).count do |group|
          issue = left.delete(same_issue(left, group)) || periodical.issues.new
          update!(issue, group)
          issue.previously_new_record?
        end
        # Gone from ISFDB, or joined to another. One on file stays.
        left.each { |issue| issue.destroy! unless issue.work_id || issue.field_sources.any? }
        periodical.update!(synced_at: Time.current, barcodes: periodical.barcodes | Barcode.in_notes(publications))
        Collect.run(periodical)
        added
      end
    end

    # The issue on record that has most of these publications; one with a
    # work first, so that joining two doesn't leave the owned one behind.
    def same_issue(issues, group)
      ids = group.printings.map { |p| p["id"] }
      issues.select { |i| (i.publication_ids & ids).any? }
            .max_by { |i| [ i.work_id ? 1 : 0, (i.publication_ids & ids).size, -i.id ] }
    end

    def update!(issue, group)
      FIELDS.each { |field| issue[field] = group[field] unless issue.manual?(field) }
      issue.update!(printings: group.printings.map { |p| p.except("note") },
                    paper: group.printings.any? { |p| PeriodicalIssue.print?(p["binding"]) })
      Filing.refresh(issue) if issue.work
    end
  end
end
