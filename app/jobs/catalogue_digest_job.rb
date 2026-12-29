# Each morning, after the nightly jobs: what they changed in the catalogue,
# to Discord's #opsimath (CatalogueReport).
class CatalogueDigestJob < ApplicationJob
  queue_as :default

  def perform
    Isfdb::ImageBackupSync.warn_if_overdue
    Periodicals::Sync.warn_if_overdue
    CoverCacheWarmJob.warn_if_overdue
    CatalogueReport.post_digest
  end
end
