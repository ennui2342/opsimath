require "test_helper"

class WorkOwnPrintingsTest < ActiveSupport::TestCase
  test "a book's own ISFDB printings are those of its own title, not an omnibus's containing it" do
    work = Work.create!(title: "Wetware", literary_form: "novel")
    work.work_identifiers.create!(id_type: "isfdb_title", value: "868")
    own = ProviderEdition.create!(work:, provider: "isfdb", provider_id: "54237", title: "Wetware", provider_work_id: "868")
    ProviderEdition.create!(work:, provider: "isfdb", provider_id: "20507", title: "Live Robots", provider_work_id: "11111")
    unknown = ProviderEdition.create!(work:, provider: "isfdb", provider_id: "1", title: "Wetware") # stored before titles were kept

    assert_equal [ own, unknown ].map(&:id).sort, work.reload.own_isfdb_printings.map(&:id).sort
  end

  test "linked to a main title whose printings are all of a pen-name variant, they're its own by title" do
    work = Work.create!(title: "The Quiet War", literary_form: "novel")
    work.work_identifiers.create!(id_type: "isfdb_title", value: "923585") # as by Paul J. McAuley
    own = ProviderEdition.create!(work:, provider: "isfdb", provider_id: "250932", title: "The Quiet War", provider_work_id: "831546")
    ProviderEdition.create!(work:, provider: "isfdb", provider_id: "801131", title: "The Quiet War Omnibus", provider_work_id: "2787216")

    assert_equal [ own ], work.reload.own_isfdb_printings
  end

  test "other titles: alternates and ISFDB's variants, not the title itself respelt" do
    work = Work.create!(title: "Evening's Empires", literary_form: "novel", isfdb_variant_titles: [ "Evening’s Empires", "Imperi della sera" ])
    work.work_alternate_titles.create!(title: "Evening's Empires (The Quiet War)")

    assert_equal [ "Evening's Empires (The Quiet War)", "Imperi della sera" ], work.other_titles
  end
end
