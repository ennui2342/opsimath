module Ebay
  # Whether an entry on a "choose your own" menu is a wanted book. Entries are
  # terse and every seller has a form of their own: "Pat Cadigan - Fools",
  # "Bova, Ben -The Winds of Altair - 1983", "The Alien Way (UK)". Often only
  # the menu's title names the author ("GORDON R. DICKSON : Select titles").
  class MenuName
    # An entry's words, folded once however many books it's held against.
    class Entry
      attr_reader :words, :menu, :alone

      def initialize(label, menu_title)
        @words = TitleWords.fold(label)
        @menu = TitleWords.fold(menu_title)
        @alone = MenuName.bare(TitleWords.fold(label.gsub(/\([^)]*\)/, " ")))
      end
    end

    # Sellers drop a leading article: "Island of Dr Moreau".
    def self.bare(title) = title.sub(/\A(the|a|an) (?=.)/, "")

    def initialize(want)
      @title = self.class.bare(TitleWords.fold(want.title.split(/[:(]/).first))
      @surname = TitleWords.fold(want.author_name.to_s.sub(/,?\s+(jr|sr)\.?\z/i, "")).split.last
    end

    # The whole title, and its author in the entry or the menu's title. With
    # no author we know of named in either, the entry has to be the title and
    # nothing else: "Wizard", not "Wizard of Earthsea".
    def on?(entry)
      return false if @title.blank? || !named?(entry.words, @title)

      (@surname && (named?(entry.words, @surname) || named?(entry.menu, @surname))) || entry.alone == @title
    end

    private

    def named?(words, name) = " #{words} ".include?(" #{name} ")
  end
end
