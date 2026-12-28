# Nightly: every magazine's issues from ISFDB (docs/MAGAZINES.md).
class PeriodicalSyncJob < ApplicationJob
  queue_as :default

  def perform = Periodicals::Sync.run
end
