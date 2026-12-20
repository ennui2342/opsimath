# A sale book graded, described and priced again from the faults Mark
# corrected on its review page (Selling::Prepare#reassess!), in the
# background: Claude looks at the photos again, which takes a while. The
# page shows it's under way while `reassessing_since` is set.
class SaleItemReassessJob < ApplicationJob
  queue_as :default

  def perform(sale_item, keep_grade: false, keep_description: false, keep_price: false)
    Selling::Prepare.new.reassess!(sale_item, keep_grade:, keep_description:, keep_price:)
  end
end
