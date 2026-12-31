# Nightly, before the 4:30 digest that posts them: new books by the
# authors in the catalogue, from ISFDB (NewReleases), then those not out yet
# from the providers that know of them sooner (ForthcomingBooks). ISFDB's are
# recorded even if the others then fail.
class NewReleasesJob < ApplicationJob
  queue_as :default

  def perform
    new = NewReleases.run
    "#{new} from ISFDB, #{ForthcomingBooks.run} not out yet"
  end
end
