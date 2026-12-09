# frozen_string_literal: true

class ProfileRecommendationService
  MIN_WATCHED_SECONDS = 180
  MIN_WATCH_PERCENTAGE = 30
  MAX_RECENT_SESSIONS = 100
  MAX_SEED_CONTENTS = 1
  MAX_CANDIDATES = 300
  SAME_TYPE_BONUS = 1.25
  CROSS_TYPE_PENALTY = 0.6
  MIN_CROSS_TYPE_OVERLAP = 0.34
  TOP_BILLING_MAX_ORDER = 4
  MAX_PEOPLE_AFFINITY = 8.0

  def initialize(profile)
    @profile = profile
  end

  def call(limit: 10, content_type: nil, basis: nil, exclude_ids: [])
    @content_type = content_type
    @basis = basis&.to_sym
    @taste = @basis ? {} : taste_data
    liked_ids = @profile.liked_contents.pluck(:id)
    disliked_ids = @profile.disliked_contents.pluck(:id)
    hidden_ids = @profile.watch_sessions.where(hidden_from_history: true).pluck(:content_id)
    unfinished_ids = @profile.continue_watchings.where(finished: false).pluck(:content_id)
    all_excluded = liked_ids + disliked_ids + hidden_ids + unfinished_ids
    all_excluded += negative_content_ids + Array(exclude_ids)
    excluded_ids = all_excluded.uniq
    signals = @basis ? basis_signals(liked_ids) : normalized_signals(liked_ids)
    signals = limit_seed_signals(signals)
    @seed_type = seed_content_type(signals)
    return signals_fallback(excluded_ids, limit) if signals.empty?

    weights = recommendation_weights(signals)
    category_weights = weights[:categories]
    return no_candidates_result(excluded_ids + signals.keys, limit) if category_weights.empty?

    candidates = category_candidates(category_weights.keys, excluded_ids + signals.keys)
    candidates += person_candidates(weights[:people].keys, excluded_ids + signals.keys)
    candidates = candidates.uniq(&:id)
    return no_candidates_result(excluded_ids + signals.keys, limit) if candidates.empty?

    ranked = rank_candidates(candidates, weights[:categories], weights[:people], weights[:decades], weights[:types])
    {
      items: diversify(ranked, category_weights, limit),
      based_on: @basis ? @basis.to_s : based_on(liked_ids),
      title: @basis ? basis_title(liked_ids, signals) : source_title(liked_ids, signals)
    }
  end

  private

  def taste_data
    stored = ProfileTasteProfile.find_by(profile_id: @profile.id)
    return stored.data if stored&.data.present?

    ProfileTasteService.new(@profile).compute
  rescue StandardError => e
    Rails.logger.warn("[Recommendations] Could not load taste profile: #{e.class} - #{e.message}")
    {}
  end

  def normalized_signals(liked_ids)
    raw = @taste["signals"] || {}
    signals = raw.each_with_object({}) { |(id, weight), result| result[id.to_s] = weight.to_f }
    signals = build_signals(liked_ids, recent_meaningful_sessions) if signals.empty?
    signals
  end

  def taste_weights(key)
    (@taste[key] || {}).each_with_object({}) { |(id, weight), result| result[id.to_s] = weight.to_f }
  end

  def popular_result(excluded_ids, limit)
    {
      items: popular_fallback(excluded_ids, limit),
      based_on: "popular",
      title: nil
    }
  end

  def empty_result
    { items: [], based_on: @basis.to_s, title: nil }
  end

  def signals_fallback(excluded_ids, limit)
    return empty_result if @basis

    { items: popular_fallback(excluded_ids, limit), based_on: "popular", title: nil }
  end

  def no_candidates_result(excluded_ids, limit)
    @basis ? empty_result : popular_result(excluded_ids, limit)
  end

  def recent_meaningful_sessions
    @profile.watch_sessions.visible_in_history
            .where("duration_watched >= ?", MIN_WATCHED_SECONDS)
            .order(started_at: :desc)
            .limit(MAX_RECENT_SESSIONS)
            .to_a
            .select { |session| session.watch_percentage >= MIN_WATCH_PERCENTAGE }
  end

  def build_signals(liked_ids, sessions)
    signals = Hash.new(0.0)
    liked_ids.each { |content_id| signals[content_id] = 4.0 }

    sessions.each do |session|
      percentage = session.watch_percentage.to_f.clamp(0.0, 100.0) / 100.0
      weight = 1.0 + (percentage * 2.0) + (session.completed? ? 0.5 : 0.0)
      signals[session.content_id.to_s] = [signals[session.content_id.to_s], weight].max
    end

    signals
  end

  # Un único seed por fila: el título mostrado y las recomendaciones comparten
  # exactamente el mismo origen, sin mezclar gustos de otras sesiones.
  def limit_seed_signals(signals)
    signals.sort_by { |_id, weight| -weight }.first(MAX_SEED_CONTENTS).to_h
  end

  def seed_content_type(signals)
    return nil if signals.empty?

    Content.where(id: signals.keys).group(:content_type).count.max_by(&:last)&.first
  end

  def negative_content_ids
    event_ids = if @profile.respond_to?(:profile_events)
                  @profile.profile_events
                          .where(event_type: %w[dislike hide abandon])
                          .pluck(:content_id).compact
                else
                  []
                end
    taste_negatives = (@taste["negative"] || {}).select { |_id, weight| weight.to_f >= 1.0 }.keys
    (event_ids + taste_negatives).map(&:to_s).uniq
  end

  def build_category_weights(signals)
    category_weights = Hash.new(0.0)
    ContentCategory.where(content_id: signals.keys).pluck(:content_id, :category_id).each do |content_id, category_id|
      category_weights[category_id] += signals[content_id]
    end
    category_weights
  end

  # Señales acotadas a un origen concreto (like/watch) para generar filas separadas.
  def basis_signals(liked_ids)
    case @basis
    when :like
      liked_ids.each_with_object({}) { |id, result| result[id.to_s] = 4.0 }
    when :watch
      build_signals([], recent_meaningful_sessions)
    else
      normalized_signals(liked_ids)
    end
  end

  def recommendation_weights(signals)
    if @basis
      {
        categories: build_category_weights(signals),
        people: build_person_weights(signals),
        decades: build_decade_weights(signals),
        types: build_type_weights(signals)
      }
    else
      weights = {
        categories: taste_weights("categories").transform_keys(&:to_i),
        people: taste_weights("people").transform_keys(&:to_i),
        decades: taste_weights("decades"),
        types: taste_weights("content_types")
      }
      weights[:categories] = build_category_weights(signals) if weights[:categories].empty?
      weights
    end
  end

  # El reparto principal pesa más que el resto: evita que un elenco grande
  # diluya la señal o que un actor secundario domine la fila.
  def billing_factor(order)
    order.present? && order.to_i <= TOP_BILLING_MAX_ORDER ? 0.6 : 0.21
  end

  def build_person_weights(signals)
    weights = Hash.new(0.0)
    cast_rows = CastMember.where(content_id: signals.keys).pluck(:content_id, :person_id, :order)
    cast_rows.each do |content_id, person_id, order|
      weights[person_id.to_s] += signals[content_id.to_s].to_f * billing_factor(order)
    end
    weights
  end

  def build_decade_weights(signals)
    weights = Hash.new(0.0)
    Content.where(id: signals.keys).pluck(:id, :year).each do |content_id, year|
      next unless year.present?

      weights[((year.to_i / 10) * 10).to_s] += signals[content_id.to_s].to_f
    end
    weights
  end

  def build_type_weights(signals)
    weights = Hash.new(0.0)
    Content.where(id: signals.keys).pluck(:id, :content_type).each do |content_id, content_type|
      next if content_type.blank?

      weights[content_type.to_s] += signals[content_id.to_s].to_f
    end
    weights
  end

  def basis_title(liked_ids, signals)
    if @basis == :like
      Content.where(id: liked_ids).order(updated_at: :desc).pick(:title)
    else
      content_id = signals.max_by(&:last)&.first
      Content.where(id: content_id).pick(:title) if content_id
    end
  end

  def candidate_scope
    scope = Content.available
    scope = scope.by_type(@content_type) if @content_type.present?
    scope
  end

  def category_candidates(category_ids, excluded_ids)
    candidate_scope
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

  def person_candidates(person_ids, excluded_ids)
    return [] if person_ids.empty?

    candidate_scope
      .joins(:cast_members)
      .where(cast_members: { person_id: person_ids })
      .where.not(id: excluded_ids)
      .left_joins(:content_analytic)
      .group("contents.id", "content_analytics.id")
      .order(Arel.sql("COALESCE(content_analytics.total_views, 0) DESC"))
      .limit(MAX_CANDIDATES)
      .includes(:image_variants, :content_badges, :content_analytic)
      .to_a
  end

  def rank_candidates(candidates, category_weights, person_weights, decade_weights, type_weights)
    ids = candidates.map(&:id)

    categories_by_content = ContentCategory.where(content_id: ids).pluck(:content_id, :category_id).group_by(&:first)
    people_by_content = CastMember.where(content_id: ids).pluck(:content_id, :person_id).group_by(&:first)
    metadata = Content.where(id: ids).pluck(:id, :year, :content_type).index_by(&:first)

    scored = candidates.filter_map do |content|
      categories = (categories_by_content[content.id] || []).map(&:last)
      people = (people_by_content[content.id] || []).map(&:last)
      year, content_type = metadata[content.id]&.values_at(1, 2)

      weights = {
        categories: category_weights,
        people: person_weights,
        decades: decade_weights,
        types: type_weights
      }
      affinity = affinity_for(categories, people, year, content_type, weights)
      affinity = adjusted_affinity(affinity, content_type)
      next if rejected_candidate?(affinity, categories, category_weights, content_type)

      # La popularidad solo desempata; la afinidad manda.
      views = [content.content_analytic&.total_views.to_i, 1].max
      freshness = [30.0 - ((Time.current - content.created_at) / 1.day), 0].max
      score = (affinity * 3.0) + (Math.log(views) * 0.1) + (freshness * 0.01) + (rand * 0.05)
      [content, score, categories]
    end

    scored.sort_by { |(_, score, _)| -score }
  end

  # Penalizar (no prohibir) el cruce de formato: serie -> película y viceversa.
  def adjusted_affinity(affinity, content_type)
    multiplier = if @seed_type.blank? || content_type == @seed_type
                   SAME_TYPE_BONUS
                 else
                   CROSS_TYPE_PENALTY
                 end
    affinity * multiplier
  end

  def rejected_candidate?(affinity, categories, category_weights, content_type)
    affinity <= 0 || weak_cross_type_match?(categories, category_weights, content_type)
  end

  # En cruce de formato se exige solape real: que la categoría compartida sea
  # parte central del candidato y no una etiqueta genérica entre muchas.
  def weak_cross_type_match?(categories, category_weights, content_type)
    return false if @seed_type.blank? || content_type == @seed_type
    return true if categories.empty?

    matched = categories.count { |id| category_weights[id.to_i].to_f.positive? }
    (matched.to_f / categories.size) < MIN_CROSS_TYPE_OVERLAP
  end

  def affinity_for(categories, people, year, content_type, weights)
    affinity = categories.sum { |id| weights[:categories][id].to_f }
    # El cast suma, pero con tope: géneros siguen mandando y un elenco grande
    # no puede tapar la falta de afinidad temática.
    matched_people = people.sum { |id| weights[:people][id].to_f }
    affinity += [matched_people, MAX_PEOPLE_AFFINITY].min * 0.6

    if year.present?
      decade = (year.to_i / 10) * 10
      affinity += weights[:decades][decade.to_s].to_f * 0.2
    end
    affinity += weights[:types][content_type].to_f * 0.3 if content_type.present?

    affinity
  end

  def diversify(ranked, category_weights, limit)
    selected = []
    category_counts = Hash.new(0)

    ranked.each do |content, _score, categories|
      primary_category = categories.max_by { |category_id| category_weights[category_id].to_f }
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
    scope = Content.most_viewed([limit, 100].min).where.not(id: excluded_ids)
    scope = scope.by_type(@content_type) if @content_type.present?

    scope.includes(:image_variants, :content_badges, :content_analytic).to_a
  end

  def based_on(liked_ids)
    @taste["based_on"].presence || (liked_ids.any? ? "like" : "watch")
  end

  def source_title(liked_ids, signals)
    @taste["source_title"].presence || begin
      if liked_ids.any?
        Content.where(id: liked_ids).order(updated_at: :desc).pick(:title)
      else
        content_id = signals.max_by(&:last)&.first
        Content.where(id: content_id).pick(:title) if content_id
      end
    end
  end
end
