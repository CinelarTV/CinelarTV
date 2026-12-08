# frozen_string_literal: true

class EventsController < ApplicationController
  before_action :authenticate_user!

  MAX_EVENTS = 100
  MAX_CLIENT_EVENT_ID = 100

  STRING_PROPERTIES = %w[source device_type device_name section image_variant_id result_content_id query].freeze
  NUMERIC_PROPERTIES = %w[position_from position_to playback_rate position seconds].freeze

  def batch
    return render(json: { error: "No profile selected" }, status: :unprocessable_entity) unless current_profile

    raw_events = Array(params[:events])
    return head(:payload_too_large) if raw_events.size > MAX_EVENTS

    valid_ids
    events = raw_events.filter_map { |raw| normalize_event(raw) }
    IngestProfileEventsJob.perform_async(current_profile.id, events) if events.any?

    head :accepted
  rescue StandardError => e
    Rails.logger.warn("[ProfileEvents] Rejected batch: #{e.class} - #{e.message}")
    head :unprocessable_entity
  end

  private

  def normalize_event(raw)
    event = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    event = event.transform_keys(&:to_s)

    type = event["event_type"].to_s
    return nil unless ProfileEvent::EVENT_TYPES.include?(type)

    client_event_id = event["client_event_id"].to_s.strip
    return nil if client_event_id.blank? || client_event_id.length > MAX_CLIENT_EVENT_ID

    content_id = valid_id(event["content_id"], @valid_content_ids)
    episode_id = valid_id(event["episode_id"], @valid_episode_ids)
    # Search/impressions without a known catalog item are still useful context.
    return nil if content_id.blank? && !%w[search].include?(type)

    {
      "event_type" => type,
      "client_event_id" => client_event_id,
      "content_id" => content_id,
      "episode_id" => episode_id,
      "occurred_at" => normalize_time(event["occurred_at"]),
      "properties" => normalize_properties(event["properties"])
    }
  end

  def valid_id(value, valid_ids)
    id = value.to_s
    return nil if id.blank? || !valid_ids.include?(id)

    id
  end

  def valid_ids
    @valid_content_ids ||= valid_record_ids(Content, "content_id")
    @valid_episode_ids ||= valid_record_ids(Episode, "episode_id")
    [@valid_content_ids, @valid_episode_ids]
  end

  def valid_record_ids(model, key)
    ids = Array(params[:events]).map { |event| read(event, key) }.compact_blank.uniq
    model.where(id: ids).pluck(:id).map(&:to_s)
  end

  def read(source, key)
    return nil unless source.respond_to?(:[])

    value = source[key] || source[key.to_sym]
    value.presence
  end

  def normalize_time(value)
    parsed = Time.iso8601(value.to_s)
    return parsed.iso8601 if parsed.between?(30.days.ago, Time.current)

    Time.current.iso8601
  rescue ArgumentError, TypeError
    Time.current.iso8601
  end

  def normalize_properties(value)
    props = if value.respond_to?(:to_unsafe_h)
              value.to_unsafe_h
            elsif value.is_a?(Hash)
              value
            else
              {}
            end

    props.each_with_object({}) do |(key, raw), result|
      key = key.to_s
      if STRING_PROPERTIES.include?(key)
        result[key] = raw.to_s.slice(0, 200)
      elsif NUMERIC_PROPERTIES.include?(key)
        result[key] = Float(raw)
      end
    rescue ArgumentError, TypeError
      next
    end
  end
end
