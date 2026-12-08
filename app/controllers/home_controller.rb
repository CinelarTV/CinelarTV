# frozen_string_literal: true

# app/controllers/home_controller.rb
class HomeController < ApplicationController
  include HomeHelper

  def homepage
    set_home_metadata

    respond_to do |format|
      format.html
      format.json { render_catalog(nil) }
    end
  end

  def movies
    set_home_metadata

    respond_to do |format|
      format.html { render "application/index" }
      format.json { render_catalog("MOVIE") }
    end
  end

  def series
    set_home_metadata

    respond_to do |format|
      format.html { render "application/index" }
      format.json { render_catalog("TVSHOW") }
    end
  end

  def browse
    category_id = params[:category_id]
    content_type = params[:content_type]
    sort = params[:sort] || "trending"

    categories = Category
                 .joins(:contents)
                 .where(contents: { available: true })
                 .group("categories.id")
                 .having("COUNT(contents.id) >= 1")
                 .order(:name)

    content = Content.includes(:categories, :content_analytic, :content_badges)

    content = content.where(content_type: content_type) if content_type.present?
    content = content.joins(:content_categories).where(content_categories: { category_id: category_id }) if category_id.present?

    content = case sort
              when "newest"
                content.order(created_at: :desc)
              when "most_liked"
                content.left_joins(:liking_profiles)
                       .group("contents.id")
                       .order(Arel.sql("COUNT(likes.profile_id) DESC"))
              else
                content.left_joins(:content_analytic)
                       .order(Arel.sql("COALESCE(content_analytics.total_views, 0) DESC"))
              end

    raw_variants = params[:img_variants]
    allowed = if raw_variants.present?
                raw_variants.split(",").map(&:strip).presence
              end
    allowed ||= %w[original medium large]

    contents_data = content.includes(:image_variants).limit(50).map do |c|
      { id: c.id, title: c.title, description: c.description,
        banner: c.image_url_for("backdrop"),
        poster: c.image_url_for("poster"),
        banner_resized: c.image_url_for("backdrop", variant: "medium"),
        cover_resized: c.image_url_for("poster", variant: "medium"),
        content_type: c.content_type,
        year: c.year, category_ids: c.category_ids,
        content_badge: c.content_badge_data,
        images: {
          poster: c.image_variants_for("poster", only: allowed),
          backdrop: c.image_variants_for("backdrop", only: allowed),
          localized_backdrop: c.image_variants_for("backdrop", only: allowed, locale: I18n.locale)
        } }
    end

    render json: {
      contents: contents_data,
      categories: categories.map { |c| { id: c.id, name: c.name } }
    }
  end

  def history
    authenticate_user!

    return render(json: { error: "No profile selected" }, status: :unprocessable_entity) unless current_profile

    respond_to do |format|
      format.html { render "application/index" }
      format.json do
        page = [params[:page].to_i, 1].max
        per_page = params[:per_page].present? ? params[:per_page].to_i.clamp(1, 50) : 24
        sessions = current_profile.watch_sessions.visible_in_history
        sessions = sessions.includes({ episode: :season }, content: %i[image_variants content_badges])
        sessions = sessions.order(started_at: :desc, id: :desc)
        total = sessions.count
        records = sessions.offset((page - 1) * per_page).limit(per_page)

        render json: {
          data: records.map { |session| history_item_payload(session) },
          meta: {
            page: page,
            per_page: per_page,
            total: total,
            total_pages: total.zero? ? 0 : (total.to_f / per_page).ceil
          }
        }
      end
    end
  end

  def hide_history
    authenticate_user!

    return render(json: { error: "No profile selected" }, status: :unprocessable_entity) unless current_profile

    session_to_hide = current_profile.watch_sessions.find(params[:id])
    current_profile.watch_sessions
                   .where(content_id: session_to_hide.content_id, episode_id: session_to_hide.episode_id)
                   .update_all(hidden_from_history: true, updated_at: Time.current)
    EventTracker.track(
      profile: current_profile,
      content: session_to_hide.content,
      episode: session_to_hide.episode,
      event_type: :hide
    )
    CinelarTV.cache.delete_matched("homepage/personal/#{current_profile.id}/*")
    head :no_content
  rescue ActiveRecord::RecordNotFound
    render json: { error: "History entry not found" }, status: :not_found
  end

  def shuffle_recommendations
    unless SiteSetting.enable_shuffle_recommendations
      render json: { error: "Shuffle recommendations is disabled" }, status: :forbidden
      return
    end

    recommendations = load_shuffle_recommendations
    Rails.logger.info("Shuffle recommendations: #{recommendations}")
    render json: recommendations, root: false
  end

  private

  def set_home_metadata
    @title = nil
    @description = SiteSetting.site_description.presence
    @banner = SiteSetting.site_logo
  end

  def render_catalog(content_type)
    # ETag compuesto: cambia cuando el catálogo, el perfil o el progreso de
    # visualización del usuario cambian, y es distinto para cada tipo.
    latest_updated = Content.maximum(:updated_at) || Time.current
    profile_version = current_profile&.updated_at.to_i
    cw_version = if current_profile
                   ContinueWatching.where(profile_id: current_profile.id).maximum(:updated_at).to_i
                 else
                   0
                 end
    watch_history_version = if current_profile
                              current_profile.watch_sessions.maximum(:updated_at).to_i
                            else
                              0
                            end
    composite_etag = Digest::MD5.hexdigest(
      "#{content_type}-#{latest_updated.to_i}-#{profile_version}-#{cw_version}-#{watch_history_version}"
    )

    return unless stale?(last_modified: latest_updated, etag: composite_etag, public: false)

    render json: catalog_data(content_type: content_type)
  end

  def history_item_payload(session)
    content = session.content
    poster = content.image_variants_for("poster", only: %w[thumbnail small medium large original])
    backdrop = content.image_variants_for("backdrop", only: %w[thumbnail small medium large original])
    episode = session.episode

    {
      id: session.id,
      content_id: content.id,
      title: content.title,
      description: content.description,
      content_type: content.content_type,
      year: content.year,
      banner: backdrop.dig("original", "webp"),
      poster: poster.dig("original", "webp"),
      images: { poster: poster, backdrop: backdrop },
      watched_at: session.started_at,
      progress: session.duration_watched,
      duration: session.total_duration,
      watch_percentage: session.watch_percentage,
      completed: session.completed?,
      episode_id: episode&.id,
      episode_title: episode&.title,
      season_number: episode&.season&.position,
      play_path: episode ? "/watch/#{content.id}/#{episode.id}" : "/watch/#{content.id}"
    }
  end
end
