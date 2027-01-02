require "test_helper"

class KnownEditionsRefreshTest < ActiveSupport::TestCase
  # A provider double: returns the editions configured per ISBN, records calls.
  class FakeProvider
    WORK_ID_TYPE = "fake_work".freeze
    attr_reader :calls

    def initialize(error: nil, **by_isbn) = (@by_isbn = by_isbn; @error = error; @calls = [])
    def name = "isfdb" # uses isfdb's settings
    def capabilities = %i[known_editions]

    def known_editions(isbns:, work_ids: [])
      @calls << { isbns:, work_ids: }
      raise @error if @error

      isbn = isbns.find { |i| @by_isbn.key?(i) }
      work_id, editions = @by_isbn.fetch(isbn, [ nil, [] ])
      Providers::KnownEditions.new(work_ids: [ work_id ].compact, editions:)
    end
  end

  setup do
    @work = Work.create!(title: "Crossfire", literary_form: "novel")
    edition = Edition.create!(format: "hardcover")
    EditionContent.create!(work: @work, edition:)
    EditionIdentifier.create!(edition:, id_type: "isbn13", value: "9780765304674")
  end

  def ed(id, overrides = {})
    Providers::Edition.new({ provider: "isfdb", id:, publisher: "Tor", binding: "hc", isbn13: "9780765304674",
                             cover_url: "https://covers.test/#{id}.jpg" }.merge(overrides))
  end

  def refresh(provider, **) = KnownEditionsRefresh.new(provider:, refetch_before: nil, **).run

  test "stores the provider's editions and its id for the work, and when it asked" do
    provider = FakeProvider.new("9780765304674" => [ "1911", [ ed("1"), ed("2", binding: "pb", isbn13: "9780765343895") ] ])

    result = refresh(provider)

    assert_equal %w[1 2], @work.provider_editions.order(:provider_id).pluck(:provider_id)
    assert_equal [ [ "fake_work", "1911", "isbn_lookup" ] ], @work.work_identifiers.pluck(:id_type, :value, :source)
    assert_equal [ "9780765304674" ], ProviderEditionRefresh.find_by!(work: @work, provider: "isfdb").queried_isbns
    assert_equal 1, result.refreshed
  end

  test "a link pruned as a different work (TitleLinkPrune) isn't put back" do
    @work.work_identifiers.create!(id_type: "fake_work_rejected", value: "1911")
    provider = FakeProvider.new("9780765304674" => [ "1911", [ ed("1") ] ])

    refresh(provider)

    assert_not @work.work_identifiers.exists?(id_type: "fake_work")
  end

  test "a work the provider already identified is asked by its id next time" do
    @work.work_identifiers.create!(id_type: "fake_work", value: "1911")
    provider = FakeProvider.new

    refresh(provider)

    assert_equal [ "1911" ], provider.calls.sole[:work_ids]
  end

  test "keeps an edition's row id, updates it, drops what the provider no longer lists — never another provider's rows" do
    kept = @work.provider_editions.create!(provider: "isfdb", provider_id: "1", publisher: "Old")
    @work.provider_editions.create!(provider: "isfdb", provider_id: "99")
    other = @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL1M")

    refresh(FakeProvider.new("9780765304674" => [ "1911", [ ed("1") ] ]))

    assert_equal [ kept.id, other.id ].sort, @work.provider_editions.pluck(:id).sort
    assert_equal "Tor", kept.reload.publisher
  end

  test "a sudden empty answer deletes nothing, and the book is asked again; one never linked is cleared" do
    kept = @work.provider_editions.create!(provider: "isfdb", provider_id: "1", publisher: "Tor")
    link = @work.work_identifiers.create!(id_type: "fake_work", value: "1911")

    refresh(FakeProvider.new)
    assert_equal [ kept ], @work.provider_editions.reload.to_a
    assert_not ProviderEditionRefresh.exists?(work: @work)

    link.destroy!
    refresh(FakeProvider.new)
    assert_empty @work.provider_editions.reload
  end

  test "skips a work fetched recently with unchanged ISBNs; re-asks when its ISBNs change" do
    ProviderEditionRefresh.create!(work: @work, provider: "isfdb", refreshed_at: 1.day.ago, queried_isbns: [ "9780765304674" ])
    @work.provider_editions.create!(provider: "isfdb", provider_id: "1") # found something: no title-fallback retry
    assert_equal 0, refresh(FakeProvider.new).due

    ProviderEditionRefresh.find_by(work: @work).update!(queried_isbns: [ "9999999999999" ])
    assert_equal 1, refresh(FakeProvider.new).due
  end

  test "a book not out yet is asked about weekly, whoever knows its date" do
    ProviderEditionRefresh.create!(work: @work, provider: "isfdb", refreshed_at: 8.days.ago, queried_isbns: [ "9780765304674" ])
    @work.provider_editions.create!(provider: "isfdb", provider_id: "1")
    slow = { max_age: 30.days }
    assert_equal 0, refresh(FakeProvider.new, **slow).due

    @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL1M", publish_date: 1.year.from_now.year.to_s)
    assert_equal 1, refresh(FakeProvider.new, **slow).due
  end

  test "no more than its nightly limit; the rest stay due" do
    2.times { |n| Work.create!(title: "Book #{n}", literary_form: "novel") }

    assert_equal 2, refresh(FakeProvider.new, per_run: 2).refreshed
    assert_equal 1, refresh(FakeProvider.new, per_run: 2).refreshed
  end

  test "a provider whose allowance is spent isn't asked again that night" do
    2.times { |n| Work.create!(title: "Book #{n}", literary_form: "novel") }
    provider = FakeProvider.new(error: Providers::AllowanceSpent.new("spent"))

    assert_equal 0, refresh(provider, pool_size: 1).refreshed
    assert_equal 1, provider.calls.size
  end

  test "every lookup failing is an error, for the job to raise" do
    KnownEditionsRefresh::ALL_FAILED.times { |n| Work.create!(title: "Book #{n}", literary_form: "novel") }

    assert_raises(RuntimeError) { refresh(FakeProvider.new(error: RuntimeError.new("down"))) }
  end

  test "a provider new to the catalogue is stored but not announced" do
    works = (1..KnownEditionsRefresh::FIRST_PASS).map { |n| { title: "Book #{n}", literary_form: "novel" } }
    Work.insert_all!(works.map { |w| w.merge(created_at: Time.current, updated_at: Time.current) })

    assert_no_difference(-> { CatalogueEvent.count }) { refresh(FakeProvider.new("9780765304674" => [ "1911", [ ed("1") ] ])) }
    assert_equal 1, @work.provider_editions.count

    # Nor one asked about on its own, as it's wanted.
    other = Work.create!(title: "Nexus", literary_form: "novel")
    other.create_want!(seed_isbns: [ "9780765304681" ])
    provider = FakeProvider.new("9780765304681" => [ "1912", [ ed("7", isbn13: "9780765304681") ] ])
    ProviderEditionRefresh.where.not(work: @work).delete_all
    assert_no_difference(-> { CatalogueEvent.count }) { KnownEditionsRefresh.new(provider:).refresh_one(other.reload) }
    assert_equal 1, other.provider_editions.count

    Work.where("title like 'Book %'").delete_all # the catalogue all asked about
    other.provider_editions.delete_all
    other.work_identifiers.delete_all
    assert_difference(-> { CatalogueEvent.where(kind: "linked").count }) { KnownEditionsRefresh.new(provider:).refresh_one(other.reload) }
  end

  test "another provider's ISBNs aren't used for a book this one has already found" do
    @work.provider_editions.create!(provider: "isfdb", provider_id: "1")
    @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL1M", title: "Crossfire", isbn13: "9780000000011", language: "eng")
    provider = FakeProvider.new
    refresh(provider)

    assert_equal [ "9780765304674" ], provider.calls.first[:isbns]
  end

  # Google Books: an ISBN finds a printing, not which book it is.
  class LooseProvider < FakeProvider
    def capabilities = %i[known_editions search_works loose_isbns]
    def known_editions(isbns:, work_ids: []) = super.tap { |k| k.work_ids = work_ids }

    def search_works(title:, author:, complete:)
      [ Providers::Work.new(id: "Crossfire|Nancy Kress", title: "Crossfire", authors: [ "Nancy Kress" ], languages: [ "en" ],
                            editions: [ Providers::Edition.new(provider: "isfdb", id: "9", title: "Crossfire", author_names: [ "Nancy Kress" ]) ]) ]
    end
  end

  test "a printing found by ISBN doesn't settle which book it is; one agreeing on neither title nor author is left out" do
    @work.work_contributors.create!(contributor: Contributor.for_name!("Nancy Kress"), role: "author")
    found = [ ed("1", title: "Crossfire", author_names: [ "N. Kress" ]), ed("2", title: "Fire Cross", author_names: [ "Nancy Kress" ]),
              ed("3", title: "Something Else", author_names: [ "Brenda Jackson" ]) ]

    refresh(LooseProvider.new("9780765304674" => [ nil, found ]))

    assert_equal %w[1 2 9], @work.provider_editions.pluck(:provider_id).sort
    assert_equal "Crossfire|Nancy Kress", @work.work_identifiers.sole.value
  end

  test "another provider's ISBN for the next book in the series isn't passed on" do
    @work.update!(title: "Luna: Wolf Moon")
    @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL1M", title: "Luna: Moon Rising", isbn13: "9781250259547", language: "eng")
    provider = FakeProvider.new
    refresh(provider)

    assert_equal [ "9780765304674" ], provider.calls.first[:isbns]
  end

  test "due-ness is per provider" do
    ProviderEditionRefresh.create!(work: @work, provider: "openlibrary", refreshed_at: 1.hour.ago, queried_isbns: [ "9780765304674" ])

    assert_equal 1, refresh(FakeProvider.new).due # isfdb has never been asked
  end

  test "a provider failure leaves the work due" do
    result = refresh(FakeProvider.new(error: RuntimeError.new("down")))

    assert_equal 0, result.refreshed
    assert_not ProviderEditionRefresh.exists?(work: @work)
  end

  test "a work with no ISBN and no provider id is still asked, and marked as asked" do
    bare = Work.create!(title: "No ISBN", literary_form: "novel")
    provider = FakeProvider.new

    refresh(provider)

    assert_includes provider.calls, { isbns: [], work_ids: [] }
    assert ProviderEditionRefresh.exists?(work: bare, provider: "isfdb")
  end

  test "another provider's English ISBNs of the book help this one find it; translations and omnibuses don't" do
    @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL1M", title: "Crossfire", isbn13: "9780000000011", language: "eng")
    @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL2M", title: "Crossfire", isbn13: "9780000000022", language: "ger")
    @work.provider_editions.create!(provider: "openlibrary", provider_id: "OL3M", title: "The Crossfire Omnibus", isbn13: "9780000000033", language: "eng")
    provider = FakeProvider.new

    refresh(provider)

    assert_equal [ "9780765304674", "9780000000011" ], provider.calls.find { |c| c[:isbns].include?("9780765304674") }[:isbns]
  end

  test "the migration carried ISFDB's step 2 timestamps over" do
    assert ProviderEditionRefresh.column_names.include?("queried_isbns")
    assert_not Work.column_names.include?("known_editions_refreshed_at")
  end

  test "a work found empty before the title fallback is asked again; one with editions isn't" do
    bare = Work.create!(title: "Found Nothing", literary_form: "novel")
    [ @work, bare ].each do |w|
      ProviderEditionRefresh.create!(work: w, provider: "isfdb", refreshed_at: KnownEditionsRefresh::TITLE_FALLBACK_SINCE - 1.hour,
                                     queried_isbns: w == @work ? [ "9780765304674" ] : [])
    end
    @work.provider_editions.create!(provider: "isfdb", provider_id: "1")
    provider = FakeProvider.new

    # A day after the fallback improved: both refreshes are within the week
    # (it failed once that week had passed, 2026-11-15).
    travel_to(KnownEditionsRefresh::TITLE_FALLBACK_SINCE + 1.day) { refresh(provider) }

    assert_equal 1, provider.calls.size # only Found Nothing
    assert_equal [], provider.calls.sole[:isbns]
  end

  test "new printings are announced only when worth it: a new edition out, or a new cover for a wanted book" do
    @work.provider_editions.create!(provider: "isfdb", provider_id: "1", binding: "hc", publish_date: "2003")
    ProviderEditionRefresh.create!(work: @work, provider: "isfdb", refreshed_at: 1.year.ago, queried_isbns: [])
    recent = (Date.current.year).to_s
    provider = FakeProvider.new("9780765304674" => [ "1911", [ ed("1", binding: "hc", publish_date: "2003"),
                                                              ed("2", binding: "pb", publish_date: "1972"),          # old: silent
                                                              ed("3", binding: "pb", publish_date: recent),          # new edition out
                                                              ed("4", binding: "audio", publish_date: recent),       # not physical
                                                              ed("5", binding: "hc", publish_date: recent, publisher: "SFBC") ] ]) # book club

    refresh(provider)

    event = CatalogueEvent.find_by!(kind: "new_printings")
    assert_equal 1, event.details["count"]
    assert_match(/1 new edition known in ISFDB \(Tor #{recent}\)/, event.summary)
  end

  test "a printing that goes and comes back isn't announced again; a new one still is" do
    recent = Date.current.year.to_s
    answer = lambda do |*ids|
      travel 8.days
      refresh(FakeProvider.new("9780765304674" => [ "1911", ids.map { |id| ed(id, publish_date: recent) } ]))
      CatalogueEvent.where(kind: "new_printings").order(:id).map { |e| e.details["provider_ids"] }
    end

    assert_empty answer.("1", "2") # the first fill
    assert_equal [ [ "3" ] ], answer.("1", "3")
    assert_equal [ [ "3" ] ], answer.("1")
    assert_equal [ [ "3" ] ], answer.("1", "2", "3"), "2 and 3 are back, not new"
    assert_equal [ [ "3" ], [ "4" ] ], answer.("3", "4")
    assert_equal %w[1 2 3 4], ProviderEditionRefresh.find_by!(work: @work).seen_ids.sort
  end

  test "printings fetched before refetch_before are fetched again" do
    work = Work.create!(title: "The Snow Queen", literary_form: "novel")
    ProviderEditionRefresh.create!(work:, provider: "isfdb", refreshed_at: 1.hour.ago, queried_isbns: [])
    ProviderEdition.create!(work:, provider: "isfdb", provider_id: "1")
    provider = Providers::Isfdb.new

    before = KnownEditionsRefresh.new(provider:, refetch_before: 2.hours.ago, deadline: 0.seconds).run.due
    assert_equal before + 1, KnownEditionsRefresh.new(provider:, refetch_before: Time.current, deadline: 0.seconds).run.due
  end
end
