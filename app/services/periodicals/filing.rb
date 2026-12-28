module Periodicals
  # Puts a magazine's issues on file: each a Work (form "periodical") with
  # the printing Mark has as its edition, as a book has. Its details come
  # from its magazine's records, never from an ISFDB title record.
  class Filing
    FORM = "periodical".freeze

    class << self
      # The ticked issues, owned: `printings` {issue id => publication id}
      # where Mark said which; else its first paper one. -> the issues added
      def own!(issues, printings: {})
        editions = []
        added = Work.transaction do
          issues.select do |issue|
            next if issue.status == :owned

            printing = issue.printings.find { |p| p["id"].to_s == printings[issue.id.to_s].to_s } || issue.paper_printings.first || issue.printings.first
            next unless printing

            work = issue.work || Work.create!(title: issue.name, literary_form: FORM, original_publication_year: issue.year, field_sources: { "title" => FORM })
            issue.update!(work:, wish: nil, periodical_want: nil)
            known_printings(issue)
            edition = existing(work, printing) || build_edition(work, printing)
            EditionHolding.copy(edition)&.update!(disposition: "owned") || Copy.create!(edition:, disposition: "owned")
            editions << edition.id
          end
        end
        ActiveRecord.after_all_transactions_commit { PeriodicalCoversJob.perform_later(editions) } if editions.any?
        added
      end

      # Ticked by mistake: off the catalogue again, and a gap. Not one with
      # a reading, a review or a sale, which would go with it. -> those removed
      def disown!(issues)
        issues.select do |issue|
          work = issue.work
          next if work.nil? || work.readings.any? || work.review || SaleItem.exists?(copy_id: Copy.where(edition: work.editions).select(:id))

          WorkRemoval.run(work)
          issue.reload
        end
      end

      # Its name and known printings, after the issue's record changes.
      def refresh(issue)
        work = issue.work
        known_printings(issue)
        return if work.title == issue.name || work.field_sources["title"] == "manual"

        TitleCleanup.retitle(work, issue.name, source: FORM)
      end

      private

      def existing(work, printing)
        work.editions.find { |e| e.edition_identifiers.any? { |i| i.id_type == "isfdb" && i.value == printing["id"].to_s } }
      end

      def build_edition(work, printing)
        record = provider_edition(printing)
        edition = Edition.create!
        EditionContent.create!(work:, edition:)
        fields = AddBook::Create.fields(record).except(:cover_image) # the cover follows, in PeriodicalCoversJob
        fields.merge!(format: "paperback", format_detail: "magazine") if PeriodicalIssue.print?(printing["binding"])
        Enrichment::SourceRecorder.record(entity: edition, provider: "isfdb", external_id: record.id, raw_payload: record.to_h, fields:)
        AddBook::Create.record_identifiers(edition, [ record ])
        edition
      end

      # The nightly refresh keeps an edition right from the printing it
      # is, looked up among the work's own (AnchoredRefresh).
      def known_printings(issue)
        now = Time.current
        rows = issue.printings.map do |printing|
          provider_edition(printing).to_h.slice(:isbn13, :publisher, :binding, :publish_date, :page_count, :cover_url, :cover_artist)
            .merge(work_id: issue.work_id, provider: "isfdb", provider_id: printing["id"].to_s, title: issue.name, created_at: now, updated_at: now)
        end
        issue.work.provider_editions.where(provider: "isfdb").where.not(provider_id: rows.pluck(:provider_id)).delete_all
        rows.each do |row|
          known = ProviderEdition.find_or_initialize_by(row.slice(:work_id, :provider, :provider_id))
          known.update!(row.except(:created_at, :updated_at))
        end
      end

      def provider_edition(printing)
        isbn = printing["isbn"].to_s
        Providers::Edition.new(provider: "isfdb", id: printing["id"].to_s, title: printing["title"],
                               isbn13: (isbn.length == 10 ? Isbn.to_13(isbn) : isbn.presence), publisher: printing["publisher"].presence,
                               binding: printing["binding"].presence, publish_date: printing["date"].presence, page_count: printing["page_count"],
                               cover_url: printing["cover_url"].to_s.split("|").first.presence,
                               cover_artist: Array(printing["cover_artists"]).join(", ").presence)
      end
    end
  end
end
