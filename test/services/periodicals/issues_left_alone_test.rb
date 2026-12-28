require "test_helper"

module Periodicals
  # A magazine issue's ISFDB title record is a year of its editor's work
  # ("Interzone - 1985"), shared by other issues. Whatever takes a book's
  # details from its title record must leave an issue alone. Each is run on
  # a book in the same state too, to show the test would catch it.
  class IssuesLeftAloneTest < ActiveSupport::TestCase
    setup do
      @book, @issue = [ "Some Novel", "Interzone #12" ].map { |title| work(title) }
      Periodical.create!(name: "Interzone").issues.create!(title: "Interzone", number: "12", work: @issue)
      @both = Work.where(id: [ @book.id, @issue.id ])
    end

    def work(title)
      Work.create!(title:, literary_form: "novel", isfdb_main_title: "#{title} - 1985").tap do |w|
        w.work_identifiers.create!(id_type: "isfdb_title", value: "77", source: "editions")
        w.provider_editions.create!(provider: "isfdb", provider_id: "p#{w.id}", provider_work_id: "77", title:, series_id: 25495, series_name: "Interzone")
      end
    end

    # /titles/77, and a note of anything else asked.
    def client
      @client ||= Object.new.tap do |c|
        c.define_singleton_method(:asked) { @asked ||= Queue.new }
        c.define_singleton_method(:title) do |id|
          asked << id
          { "id" => 77, "title" => "Interzone - 1985", "variants" => [],
            "main" => { "id" => 77, "title" => "Interzone - 1985", "type" => "NOVEL", "year" => 1985, "authors" => [], "author_aliases" => [] } }
        end
      end
    end

    test "Work.books is every work but the issues" do
      assert_equal [ @book ], @both.books.to_a
      PeriodicalIssue.create!(periodical: Periodical.sole, title: "Interzone") # a gap, with no work
      assert_equal [ @book ], @both.books.to_a
    end

    test "titles, forms and years" do
      assert_equal 1, Isfdb::MainTitles.run(@both, client:)
      assert_nil @issue.reload.isfdb_titles_checked_at
      assert_equal [ @book ], TitleCleanup.plan(@both).map(&:work)
    end

    test "series" do
      assert_equal [ @book ], WorkSeriesSync.plan(@both).map(&:work)
    end

    test "authors" do
      AuthorCleanup.plan(works: @both, client:)
      assert_equal 1, client.asked.size
    end

    test "links from editions" do
      [ @book, @issue ].each do |w|
        w.work_identifiers.update_all(value: "5")
        edition = Edition.create!(format: "paperback")
        EditionContent.create!(work: w, edition:)
        edition.edition_identifiers.create!(id_type: "isfdb", value: "p#{w.id}")
      end
      other = client
      other.define_singleton_method(:title) { |id| { "id" => id, "title" => "T#{id}", "main" => { "id" => id } } }
      assert_nil Isfdb::WorkLinks.sync(@issue.reload, apply: false, client: other)
      assert_equal @book, Isfdb::WorkLinks.sync(@book.reload, apply: false, client: other).work
    end

    test "known printings: neither fetched nor matched by title" do
      asked = []
      provider = Object.new
      provider.define_singleton_method(:name) { "isfdb" }
      provider.define_singleton_method(:capabilities) { [] }
      provider.define_singleton_method(:known_editions) { |isbns:, work_ids:| asked << work_ids and raise "enough" }
      provider.define_singleton_method(:class) { Providers::Isfdb }
      refresh = KnownEditionsRefresh.new(provider:)
      refresh.refresh_one(@issue)
      assert_empty asked
      refresh.refresh_one(@book)
      assert_equal 1, asked.size
    end

    test "merging an issue's work into another takes the issue along" do
      WorkMerge.merge!(keep: @book, drop: @issue, force: true)
      assert_equal @book, PeriodicalIssue.sole.work
    end

    test "removing the work leaves the issue, as a gap" do
      @issue.destroy!
      assert_nil PeriodicalIssue.sole.work_id
    end
  end
end
