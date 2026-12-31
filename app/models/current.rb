class Current < ActiveSupport::CurrentAttributes
  attribute :session, :api_token
  # Set while a background job runs (ApplicationJob): a catalogue change
  # made outside one, and not by Mark on the web, is a correction run by
  # hand (CatalogueEvent).
  attribute :job
  # Covers whose picture has changed (HasCoverImage.version).
  attribute :cover_versions
  delegate :user, to: :session, allow_nil: true
end
