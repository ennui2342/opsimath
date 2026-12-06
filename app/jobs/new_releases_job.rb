# Nightly, before the 4:30 digest that posts them: new books by the
# authors in the catalogue (NewReleases).
class NewReleasesJob < ApplicationJob
  queue_as :default

  def perform = NewReleases.run
end
