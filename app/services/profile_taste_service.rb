# frozen_string_literal: true

# Builds a materialized "taste profile" for a profile from explicit feedback
# (likes/dislikes), watch sessions and the profile_events stream.
#
# Recent activity weighs more than old activity (exponential half-life decay),
# and negative signals (dislikes, hidden history, abandoned plays) subtract
# from the affinity of a title instead of being silently ignored.
class ProfileTasteService
  HALF_LIFE_DAYS = 45
  LOOKBACK_DAYS = 90
  MAX_EVENTS = 5_000
  MAX_SESSIONS = 500

  LIKE_WEIGHT = 4.0
  TOP_BILLING_MAX_ORDER = 4
  DISLIKE_WEIGHT = 3.0
  HIDE_WEIGHT = 4.0
  SEARCH_CLICK_WEIGHT = 2.0
  REWATCH_WEIGHT = 2.5
  ABANDON_WEIGHT = 0.5

  def initialize(profile)
    @profile = profile
  end

  def compute
    @now = Time.current
    @scores = Hash.new(0.0)
    @negative = Hash.new(0.0)
    @impressions = Hash.new(0)
    @watch_seconds = 0.0
    @completed = 0
    @abandoned = 0
    @hours = Hash.new(0)
    @devices = Hash.new(0)
    @sources = Hash.new(0)
    @queries = Hash.new(0)

    @liked_ids = @profile.liked_contents.pluck(:id)
    @disliked_ids = @profile.disliked_contents.pluck(:id)
    @hidden_ids = @profile.watch_sessions.where(hidden_from_history: true).pluck(:content_id).uniq
    @unliked_ids = if @profile.respond_to?(:profile_events)
                     @profile.profile_events.where(event_type: "unlike").pluck(:content_id).compact.map(&:to_s)
                   else
                     []
                   end

    collect_explicit_feedback
    collect_watch_sessions
    collect_events

    scores = final_scores
    {
      "version" => 1,
      "calculated_at" => @now.iso8601,
      "categories" => round_weights(category_weights(scores)),
      "people" => round_weights(person_weights(scores)),
      "decades" => round_weights(decade_weights(scores)),
      "content_types" => round_weights(type_weights(scores)),
      "signals" => round_weights(scores),
      "negative" => round_weights(@negative),
      "impressions" => @impressions,
      "watch_seconds" => @watch_seconds.round,
      "completed" => @completed,
      "abandoned" => @abandoned,
      "peak_hour" => @hours.max_by(&:last)&.first,
      "hours" => @hours,
      "devices" => @devices,
      "sources" => @sources,
      "search_queries" => @queries.sort_by { |_, count| -count }.first(10).map(&:first),
      "based_on" => based_on(scores),
      "source_title" => source_title(scores)
    }
  end

  private

  def collect_explicit_feedback
    @liked_ids.reject { |id| @unliked_ids.include?(id.to_s) }.each { |id| add_positive(id, LIKE_WEIGHT) }
    @disliked_ids.each { |id| add_negative(id, DISLIKE_WEIGHT) }
    @hidden_ids.each { |id| add_negative(id, HIDE_WEIGHT) }
  end

  def collect_watch_sessions
    sessions = @profile.watch_sessions
                       .visible_in_history
                       .where(started_at: LOOKBACK_DAYS.days.ago..)
                       .order(started_at: :desc)
                       .limit(MAX_SESSIONS)

    sessions.each do |session|
      next if session.content_id.blank?

      percentage = session.watch_percentage.to_f.clamp(0.0, 100.0) / 100.0
      weight = session.completed? ? 3.5 : (1.0 + (percentage * 2.0))
      add_positive(session.content_id, weight * decay(session.started_at))

      @watch_seconds += session.duration_watched.to_f
      @completed += 1 if session.completed?
      @abandoned += 1 if !session.completed? && percentage < 0.1
      @hours[session.started_at.hour] += 1 if session.started_at
    end
  end

  def collect_events
    return unless @profile.respond_to?(:profile_events)

    events = @profile.profile_events
                     .where(occurred_at: LOOKBACK_DAYS.days.ago..)
                     .order(:occurred_at)
                     .limit(MAX_EVENTS)

    events.each do |event|
      props = (event.properties || {}).stringify_keys
      collect_event_context(event, props)
      collect_event_feedback(event)
    end
  end

  def collect_event_context(event, props)
    case event.event_type
    when "play_start"
      @sources[props["source"].to_s] += 1 if props["source"].present?
      @devices[props["device_type"].to_s] += 1 if props["device_type"].present?
      @hours[event.occurred_at.hour] += 1
    when "search"
      query = props["query"].to_s.strip.downcase.slice(0, 100)
      @queries[query] += 1 if query.present?
    when "impression"
      @impressions[event.content_id.to_s] += 1 if event.content_id.present?
    end
  end

  def collect_event_feedback(event)
    content_id = event.content_id
    factor = decay(event.occurred_at)

    case event.event_type
    when "like"
      add_positive(content_id, LIKE_WEIGHT)
    when "dislike"
      add_negative(content_id, DISLIKE_WEIGHT)
    when "hide"
      add_negative(content_id, HIDE_WEIGHT)
    when "search_click"
      add_positive(content_id, SEARCH_CLICK_WEIGHT * factor)
    when "content_click"
      add_positive(content_id, 1.0 * factor)
    when "rewatch"
      add_positive(content_id, REWATCH_WEIGHT * factor)
    when "complete"
      add_positive(content_id, 3.5 * factor)
      @completed += 1
    when "abandon"
      add_negative(content_id, ABANDON_WEIGHT * factor)
      @abandoned += 1
    end
  end

  def add_positive(content_id, weight)
    return if content_id.blank? || weight <= 0
    return if @unliked_ids.include?(content_id.to_s)

    @scores[content_id.to_s] = [@scores[content_id.to_s], weight].max
  end

  def add_negative(content_id, weight)
    return if content_id.blank? || weight <= 0

    @negative[content_id.to_s] += weight
  end

  def final_scores
    ids = (@scores.keys | @negative.keys)
    ids.each_with_object({}) do |id, result|
      score = @scores[id].to_f - (@negative[id].to_f * 0.5)
      result[id] = score if score.positive?
    end
  end

  def category_weights(scores)
    weights = Hash.new(0.0)
    ContentCategory.where(content_id: scores.keys).pluck(:content_id, :category_id).each do |content_id, category_id|
      weights[category_id.to_s] += scores[content_id.to_s].to_f
    end
    weights
  end

  def person_weights(scores)
    weights = Hash.new(0.0)
    cast_rows = CastMember.where(content_id: scores.keys).pluck(:content_id, :person_id, :order)
    cast_rows.each do |content_id, person_id, order|
      weights[person_id.to_s] += scores[content_id.to_s].to_f * billing_factor(order)
    end
    weights
  end

  # Reparto principal (top 5 por billing) pesa más que el resto del elenco.
  def billing_factor(order)
    order.present? && order.to_i <= TOP_BILLING_MAX_ORDER ? 0.6 : 0.21
  end

  def decade_weights(scores)
    weights = Hash.new(0.0)
    Content.where(id: scores.keys).pluck(:id, :year).each do |content_id, year|
      next unless year.present?

      weights[((year.to_i / 10) * 10).to_s] += scores[content_id.to_s].to_f
    end
    weights
  end

  def type_weights(scores)
    weights = Hash.new(0.0)
    Content.where(id: scores.keys).pluck(:id, :content_type).each do |content_id, content_type|
      next if content_type.blank?

      weights[content_type.to_s] += scores[content_id.to_s].to_f
    end
    weights
  end

  def based_on(scores)
    return "like" if active_liked_ids.any?
    return "search" if @queries.any?

    scores.any? ? "watch" : "popular"
  end

  def active_liked_ids
    @liked_ids.reject { |id| @unliked_ids.include?(id.to_s) }
  end

  def source_title(scores)
    return Content.where(id: active_liked_ids).order(updated_at: :desc).pick(:title) if active_liked_ids.any?

    top_id = scores.max_by(&:last)&.first
    Content.where(id: top_id).pick(:title) if top_id.present?
  end

  def decay(time)
    return 0.0 if time.blank?

    days = [(@now - time) / 1.day, 0].max
    0.5**(days / HALF_LIFE_DAYS)
  end

  def round_weights(weights)
    weights.transform_values { |value| value.round(4) }
  end
end
