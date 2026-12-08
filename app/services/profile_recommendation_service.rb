# frozen_string_literal: true

class ProfileRecommendationService
  MIN_WATCHED_SECONDS = 180
  MAX_RECENT_SESSIONS = 100
  MAX_CANDIDATES = 300

  def initialize(profile)
    @profile = profile
  end

  def call(limit: 10)
    liked_ids = @profile.liked_contents.pluck(:id)
    disliked_ids = @profile.disliked_contents.pluck(:id)
    sessions = recent_meaningful_sessions
    signals = build_signals(liked_ids, sessions)
    unfinished_ids = @profile.continue_watchings.where(finished: false).pluck(:content_id)
    excluded_ids = (liked_ids + disliked_ids + unfinished_ids).uniq

    if signals.empty?
      return {
        items: popular_fallback(excluded_ids, limit),
        based_on: "popular",
        title: nil
      }
    end

    category_weights = build_category_weights(signals)
    return popular_result(excluded_ids + signals.keys, limit) if category_weights.empty?

    candidates = category_candidates(category_weights.keys, excluded_ids + signals.keys)
    return popular_result(excluded_ids + signals.keys, limit) if candidates.empty?

    ranked = rank_candidates(candidates, category_weights)
    {
      items: diversify(ranked, category_weights, limit),
      based_on: liked_ids.any? ? "like" : "watch",
      title: source_title(liked_ids, sessions)
    }
  end

  private

  def popular_result(excluded_ids, limit)
    {
      items: popular_fallback(excluded_ids, limit),
      based_on: "popular",
      title: nil
    }
  end

  def recent_meaningful_sessions
    @profile.watch_sessions.visible_in_history
            .where("duration_watched >= ? OR completed = TRUE", MIN_WATCHED_SECONDS)
            .order(started_at: :desc)
            .limit(MAX_RECENT_SESSIONS)
            .to_a
  end

  def build_signals(liked_ids, sessions)
    signals = Hash.new(0.0)
    liked_ids.each { |content_id| signals[content_id] = 4.0 }

    sessions.each do |session|
      percentage = session.watch_percentage.to_f.clamp(0.0, 100.0) / 100.0
      weight = session.completed? ? 3.5 : (1.0 + (percentage * 2.0))
      signals[session.content_id] = [signals[session.content_id], weight].max
    end

    signals
  end

  def build_category_weights(signals)
    category_weights = Hash.new(0.0)
    ContentCategory.where(content_id: signals.keys).pluck(:content_id, :category_id).each do |content_id, category_id|
      category_weights[category_id] += signals[content_id]
    end
    category_weights
  end

  def category_candidates(category_ids, excluded_ids)
    Content.available
           .joins(:content_categories)
           .where(content_categories: { category_id: category_ids })
           .where.not(id: excluded_ids)
           .left_joins(:content_analytic)
           .group("contents.id", "content_analytics.id")
           .order(Arel.sql("COALESCE(content_analytics.total_views, 0) DESC"))
           .limit(MAX_CANDIDATES)
           .includes(:image_variants, :content_badges, :content_analytic)
           .to_a
  end

  def rank_candidates(candidates, category_weights)
    category_map = ContentCategory.where(content_id: candidates.map(&:id))
                                  .pluck(:content_id, :category_id)
                                  .group_by(&:first)

    scored_candidates = candidates.map do |content|
      categories = (category_map[content.id] || []).map(&:last)
      affinity = categories.sum { |category_id| category_weights[category_id] }
      views = [content.content_analytic&.total_views.to_i, 1].max
      freshness = [30.0 - ((Time.current - content.created_at) / 1.day), 0].max
      score = affinity + (Math.log(views) * 0.4) + (freshness * 0.03) + (rand * 0.2)
      [content, score, categories]
    end

    scored_candidates.sort_by { |(_, score, _)| -score }
  end

  def diversify(ranked, category_weights, limit)
    selected = []
    category_counts = Hash.new(0)

    ranked.each do |content, _score, categories|
      primary_category = categories.max_by { |category_id| category_weights[category_id] }
      next if primary_category && category_counts[primary_category] >= 3

      selected << content
      category_counts[primary_category] += 1 if primary_category
      break if selected.size >= limit
    end

    if selected.size < limit
      selected_ids = Set.new(selected.map(&:id))
      ranked.each do |content, _score, _categories|
        next if selected_ids.include?(content.id)

        selected << content
        break if selected.size >= limit
      end
    end

    selected
  end

  def popular_fallback(excluded_ids, limit)
    Content.most_viewed([limit, 100].min)
           .where.not(id: excluded_ids)
           .includes(:image_variants, :content_badges, :content_analytic)
           .to_a
  end

  def source_title(liked_ids, sessions)
    if liked_ids.any?
      Content.where(id: liked_ids).order(updated_at: :desc).pick(:title)
    else
      content_id = sessions.first&.content_id
      Content.where(id: content_id).pick(:title) if content_id
    end
  end
end
