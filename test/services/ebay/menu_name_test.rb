require "test_helper"

module Ebay
  # Entries and menu titles as sellers wrote them, 2026-12-29.
  class MenuNameTest < ActiveSupport::TestCase
    Wanted = Struct.new(:title, :author_name)

    def on?(title, author, entry, menu = "Build Your Own Bundle") = MenuName.new(Wanted.new(title, author)).on?(MenuName::Entry.new(entry, menu))

    test "the title with its author, in the entry or the menu's title" do
      assert on?("Fools", "Pat Cadigan", "Pat Cadigan - Fools")
      assert on?("The Legion of Time", "Jack Williamson", "Williamson, Jack - The Legion of Time - 1963")
      assert on?("Santiago: A Myth of the Far Future", "Mike Resnick", "Mike Resnick - Santiago")
      assert on?("The Alien Way", "Gordon R. Dickson", "The Alien Way (UK)", "GORDON R. DICKSON : Select titles, build your library")
      assert on?("The Island of Dr. Moreau", "H.G. Wells", "Island of Dr Moreau & Other stories", "H G Wells - MVL")
      assert on?("Dayworld", "Philip José Farmer", "Farmer, Philip Jose - Dayworld")
      assert_not on?("Fools", "Pat Cadigan", "Pat Cadigan - Mind Players")
      assert_not on?("Fools", "Pat Cadigan", "Foolscap by Pat Cadigan")
    end

    test "with nobody named, only the title alone" do
      assert on?("Wizard", "John Varley", "Wizard (Good Condition)")
      assert_not on?("Wizard", "John Varley", "A Wizard of Earthsea")
      assert_not on?("Starship Troopers", "Robert A. Heinlein", "We Open On Venus Starship Troopers Book 2 Christop")
    end
  end
end
