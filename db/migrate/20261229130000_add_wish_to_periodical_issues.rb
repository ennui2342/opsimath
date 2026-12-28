# What Mark wants of an issue he doesn't have: "wanted", "not_wanted" (not
# interested), or nothing said. On the issue, not a Want: a magazine's
# hundred gaps would bury the books on the wishlist (docs/MAGAZINES.md).
class AddWishToPeriodicalIssues < ActiveRecord::Migration[8.1]
  def change
    add_column :periodical_issues, :wish, :string
  end
end
