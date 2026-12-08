# frozen_string_literal: true

class IngestProfileEventsJob
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 3

  UNIQUE_INDEX = "index_profile_events_on_client_event_id"

  def perform(profile_id, events)
    return if events.blank?

    now = Time.current
    rows = events.map do |event|
      {
        profile_id: profile_id,
        content_id: event["content_id"].presence,
        episode_id: event["episode_id"].presence,
        event_type: event["event_type"],
        occurred_at: parse_time(event["occurred_at"]) || now,
        properties: event["properties"] || {},
        client_event_id: event["client_event_id"],
        created_at: now,
        updated_at: now
      }
    end

    ProfileEvent.insert_all(rows, unique_by: UNIQUE_INDEX, record_timestamps: false)
    RefreshProfileTasteProfileJob.perform_in(10.seconds, profile_id)
  rescue StandardError => e
    Rails.logger.error("[ProfileEvents] Ingestion failed: #{e.class} - #{e.message}")
    raise
  end

  private

  def parse_time(value)
    Time.iso8601(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end
end
