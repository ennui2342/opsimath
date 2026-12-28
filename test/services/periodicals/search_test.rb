require "test_helper"

module Periodicals
  class SearchTest < ActiveSupport::TestCase
    include JobTestHelper
    include PeriodicalTestHelper

    setup { @interzone = interzone }

    def numbers(query) = Search.run(query).issues.map(&:number)

    test "by number, date or year, however it's typed" do
      { "interzone 94" => %w[94], "Interzone #94" => %w[94], "interzone no. 94" => %w[94], "interz issue 94" => %w[94],
        "interzone april 1995" => %w[94], "interzone feb 2016" => %w[262], "interzone 1995" => %w[94 95], "interzone 999" => [] }
        .each { |query, found| assert_equal found, numbers(query), query }
    end

    test "the name alone is the magazine; a book's words aren't" do
      assert_equal @interzone, Search.run("interzone").sole
      assert_nil Search.run("interzone 999").sole # he asked for an issue
      [ "interzone anthology 2", "94", "april 1995", "foundation" ].each { |q| assert_not Search.run(q).any?, q }
    end

    test "a name of common words needs them all; a name it used to have does too" do
      fsf = Periodical.create!(name: "The Magazine of Fantasy and Science Fiction")
      assert_not Search.run("science fiction").any?
      assert_equal [ fsf ], Search.run("fantasy and science fiction").periodicals

      analog = Periodical.create!(name: "Analog")
      analog.issues.create!(title: "Astounding Science-Fiction", label: "May 1950", date: "1950-05")
      analog.issues.create!(title: "Analog Science Fiction/Science Fact", label: "June 22, 1981", date: "1981-06-22")
      assert_equal [ "May 1950" ], Search.run("astounding may 1950").issues.map(&:label)
      assert_equal [ "June 22, 1981" ], Search.run("analog june 22 1981").issues.map(&:label)
      assert_not Search.run("astounding analog reader").any?
    end

    test "by an ISBN: ISFDB's for the issue, or the edition's on file" do
      issue(94).update!(printings: [ issue(94).printings.first.merge("isbn" => "9780993441370") ])
      assert_equal %w[94], numbers("978-0-9934413-7-0")
      Filing.own!([ issue(95) ])
      issue(95).work.editions.sole.edition_identifiers.create!(id_type: "isbn13", value: "9781642362183")
      assert_equal issue(95).work, Search.run("9781642362183").sole
      assert_not Search.run("9780441172719").any?
    end

    test "the name to look ISFDB's magazines up by" do
      assert_equal %w[analog interzone Locus], [ "analog april 1975", "interzone #94", "Locus no. 12" ].map { |q| Search.name_in(q) }
    end
  end
end
