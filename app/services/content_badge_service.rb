# frozen_string_literal: true

# Resuelve badges para el catálogo de forma global (no dependen de la sección
# donde se muestre el contenido). Los badges manuales de ContentBadge tienen
# prioridad sobre los automáticos, calculados a partir de métricas de uso.
class ContentBadgeService
  CACHE_KEY = "content_badges/v1"
  CACHE_TTL = 10.minutes
  MAX_PER_RULE = 50
  DEFAULT_PRIORITY = %w[manual upcoming best_rated trending most_viewed new].freeze

  class << self
    # Devuelve un mapa { content_id => badge }. Si se pasan ids, filtra el mapa.
    def badge_map(content_ids: nil)
      map = CinelarTV.cache.fetch(CACHE_KEY, expires_in: CACHE_TTL) { build_badge_map }
      return map if content_ids.nil?

      map.slice(*content_ids.map(&:to_s))
    end

    def badge_for(content)
      return nil if content.blank?

      badge_map[content.id.to_s]
    end

    def invalidate!
      CinelarTV.cache.delete(CACHE_KEY)
    end

    private

    def build_badge_map
      candidates = {}

      add_manual_badges!(candidates)
      add_automatic_badges!(candidates) if setting(:enable_auto_content_badges, true)

      priority.each_with_object({}) do |rule, resolved|
        candidates.each do |content_id, by_rule|
          next if resolved.key?(content_id)

          resolved[content_id] = by_rule[rule] if by_rule.key?(rule)
        end
      end
    end

    def add_manual_badges!(candidates)
      ContentBadge.active.ordered.each do |badge|
        content_id = badge.content_id.to_s
        candidates[content_id] ||= {}
        next if candidates[content_id].key?("manual")

        candidates[content_id]["manual"] = {
          key: badge.badge_type,
          label: badge.label,
          icon: badge.icon.presence,
          color: badge.color.presence,
          badge_type: badge.badge_type,
          source: "manual"
        }
      end
    end

    def add_automatic_badges!(candidates)
      add_upcoming!(candidates)

      available_ids = Content.available.pluck(:id).to_set

      add_best_rated!(candidates, available_ids)
      add_trending!(candidates, available_ids)
      add_most_viewed!(candidates, available_ids)
      add_new!(candidates)
    end

    # Estrenos marcados explícitamente por el administrador para mostrarse
    # públicamente antes de su publicación.
    def add_upcoming!(candidates)
      Content.public_upcoming.each do |content|
        add_candidate!(candidates, content.id, "upcoming", "upcoming", icon: "calendar")
      end
    end

    # likes / (likes + dislikes), con un mínimo de votos y de porcentaje.
    def add_best_rated!(candidates, available_ids)
      min_votes = setting(:badge_best_rated_min_votes, 5).to_i
      min_ratio = setting(:badge_best_rated_min_ratio, 80).to_f

      likes = Like.group(:content_id).count
      dislikes = Dislike.group(:content_id).count

      ratios = likes.filter_map do |content_id, like_count|
        total_votes = like_count + dislikes.fetch(content_id, 0)
        next if total_votes < min_votes

        ratio = (like_count.to_f / total_votes) * 100
        [content_id, ratio] if ratio >= min_ratio
      end

      ratios.sort_by { |_, ratio| -ratio }.first(MAX_PER_RULE).map(&:first).each do |content_id|
        next unless available_ids.include?(content_id)

        add_candidate!(candidates, content_id, "best_rated", "best_rated", icon: "star")
      end
    end

    def add_trending!(candidates, available_ids)
      days = setting(:badge_trending_days, 7).to_i
      min_plays = setting(:badge_trending_min_plays, 5).to_i

      counts = Reproduction.where("played_at >= ?", days.days.ago).group(:content_id).count
      counts.select { |_, count| count >= min_plays }
            .sort_by { |_, count| -count }
            .first(MAX_PER_RULE)
            .map(&:first)
            .each do |content_id|
        next unless available_ids.include?(content_id)

        add_candidate!(candidates, content_id, "trending", "trending", icon: "flame")
      end
    end

    def add_most_viewed!(candidates, available_ids)
      min_views = setting(:badge_most_viewed_min_views, 20).to_i

      ContentAnalytic.where("total_views >= ?", min_views)
                     .order(total_views: :desc)
                     .limit(MAX_PER_RULE)
                     .pluck(:content_id, :total_views)
                     .map(&:first)
                     .each do |content_id|
        next unless available_ids.include?(content_id)

        add_candidate!(candidates, content_id, "most_viewed", "most_viewed", icon: "eye")
      end
    end

    def add_new!(candidates)
      days = setting(:badge_new_days, 14).to_i

      Content.available
             .where("created_at >= ?", days.days.ago)
             .order(created_at: :desc)
             .limit(MAX_PER_RULE)
             .each do |content|
        key = content.content_type == "MOVIE" ? "new_movie" : "new_tvshow"
        add_candidate!(candidates, content.id, "new", key, icon: "sparkles")
      end
    end

    def add_candidate!(candidates, content_id, rule, key, icon: nil)
      content_id = content_id.to_s
      candidates[content_id] ||= {}
      return if candidates[content_id].key?(rule)

      candidates[content_id][rule] = {
        key: key,
        label: I18n.t("js.badges.#{key}", default: key.to_s.humanize),
        icon: icon,
        color: nil,
        badge_type: badge_type_for(rule),
        source: "automatic"
      }
    end

    def badge_type_for(rule)
      case rule
      when "best_rated" then "prestige"
      when "upcoming", "new" then "availability"
      else "programming"
      end
    end

    def priority
      configured = setting(:badge_priority, DEFAULT_PRIORITY.join(",")).to_s
                                                                       .split(",").map(&:strip).reject(&:blank?)
      return DEFAULT_PRIORITY if configured.empty?
      return configured if configured.include?("upcoming")

      # Instalaciones con el setting guardado antes de esta versión no incluyen
      # "upcoming"; lo añadimos para que los estrenos marcados siempre se vean.
      insert_index = configured.index("manual") ? configured.index("manual") + 1 : 0
      configured.insert(insert_index, "upcoming")
    end

    def setting(key, default)
      value = if defined_setting?(key)
                SiteSetting.public_send(key)
              end
      value.nil? ? default : value
    rescue StandardError
      default
    end

    def defined_setting?(key)
      SiteSetting.respond_to?(:defined_fields) &&
        SiteSetting.defined_fields.any? { |f| f[:key].to_s == key.to_s }
    end
  end
end
