# frozen_string_literal: true

# Server-side events: they work for every client (web, mobile/native via OAuth)
# and are authoritative for playback signals even if the browser never flushes
# its telemetry queue.
module EventTracker
  class << self
    def track(profile:, event_type:, content: nil, episode: nil, properties: {})
      return if profile.blank? || content.blank? || !ProfileEvent::EVENT_TYPES.include?(event_type.to_s)

      ProfileEvent.create!(
        profile: profile,
        content: content,
        episode: episode,
        event_type: event_type.to_s,
        occurred_at: Time.current,
        properties: properties,
        client_event_id: SecureRandom.uuid
      )
      RefreshProfileTasteProfileJob.perform_in(10.seconds, profile.id)
      true
    rescue StandardError => e
      Rails.logger.warn("[EventTracker] Could not track #{event_type}: #{e.class} - #{e.message}")
      false
    end
  end
end
