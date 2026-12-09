# frozen_string_literal: true

module Admin
  class ContentsController < Admin::BaseController
    before_action :set_content,
                  only: %i[show analytics update destroy reorder_seasons create_season sync_categories_from_tmdb find_seasons_from_tmdb
                           sync_cast_from_tmdb remove_cast_member add_cast_member sync_logo_from_tmdb sync_rating_from_tmdb
                           sync_backdrop_from_tmdb delete_localized_backdrop]
    before_action :set_season,
                  only: %i[create_episode episode_list find_episodes_from_tmdb reorder_episodes update_season
                           delete_season]
    before_action :set_episode, only: %i[edit_episode update_episode delete_episode]

    def find_recommended_metadata
      return render_error("TMDB API Key is not set") if SiteSetting.tmdb_api_key.blank?
      return render_error("Title is required") if params[:title].blank?

      configure_tmdb_api
      search_data = fetch_tmdb_data(params[:title])

      render json: { data: search_data, config: @config.as_json }
    rescue Tmdb::Error => e
      render_error("Error occurred: #{e.message}")
    rescue StandardError => e
      render_error("An error occurred: #{e.message}")
    end

    def find_seasons_from_tmdb
      return render_error("TMDB API Key is not set") if SiteSetting.tmdb_api_key.blank?
      return render_error("Content does not have a TMDB ID") if @content.tmdb_id.blank?

      configure_tmdb_api

      api_key = SiteSetting.tmdb_api_key.strip
      language = SiteSetting.default_locale

      cache_key = ["tmdb", "tv", @content.tmdb_id, "detail"].join(":")
      tmdb_data = Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
        url = "https://api.themoviedb.org/3/tv/#{@content.tmdb_id}?api_key=#{api_key}&language=#{language}"
        response = HTTParty.get(url)
        response.parsed_response
      end

      seasons = (tmdb_data["seasons"] || []).reject { |s| s["season_number"].to_i == 0 }

      existing_tmdb_ids = @content.seasons.where.not(tmdb_id: nil).pluck(:tmdb_id)

      mapped_seasons = seasons.map do |s|
        {
          tmdb_id: s["id"],
          title: s["name"],
          description: s["overview"],
          thumbnail: s["poster_path"] ? "tmdb://#{s['poster_path'].sub(%r{^/}, '')}" : nil,
          air_date: s["air_date"],
          episode_count: s["episode_count"],
          season_number: s["season_number"]
        }
      end.reject { |s| existing_tmdb_ids.include?(s[:tmdb_id]) }

      render json: { data: { seasons: mapped_seasons } }
    rescue StandardError => e
      render_error("Error fetching seasons: #{e.message}")
    end

    def create
      rating_code = content_params[:content_rating_id]
      create_params = content_params.except(:content_descriptor_keys, :content_rating_id, :localized_backdrops)
      # Resolve rating code to actual ContentRating ID
      if rating_code.present?
        rating = ContentRating.find_by(code: rating_code)
        create_params[:content_rating_id] = rating&.id
        create_params[:content_rating_code] = rating&.code
      end
      @content = Content.new(create_params)
      @content.available = false
      @content.save!

      ActiveRecord::Base.transaction do
        handle_uploaded_images

        # Assign descriptors from keys if provided
        descriptor_keys = content_params[:content_descriptor_keys]
        assign_descriptors_from_keys(@content, descriptor_keys) if descriptor_keys

        # Auto-assign categories from TMDB if enabled and category_ids not provided manually
        if SiteSetting.enable_category_auto_assignment && params[:tmdb_genre_ids].present? && content_params[:category_ids].blank?
          assign_categories_from_tmdb(params[:tmdb_genre_ids])
        end

        # Auto-assign tmdb_id if provided and not set manually
        if params[:tmdb_id].present? && content_params[:tmdb_id].blank?
          @content.tmdb_id = params[:tmdb_id]
        end

        @content.save!

        # Auto-fetch logo from TMDB if tmdb_id is set and no logo was manually uploaded
        if @content.tmdb_id.present? && params.dig(:content, :logo).blank?
          TmdbLogoFetcher.new(@content).call
        end

        # Auto-fetch content rating from TMDB if tmdb_id is set and no rating was manually assigned
        if @content.tmdb_id.present? && @content.content_rating_id.blank?
          fetch_and_assign_content_rating(@content)
        end

        audit_logger.log_content_create(@content)
        render json: { message: "Content created successfully", status: :ok }
      end
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    def show
      respond_to do |format|
        format.html
        format.json { render json: { data: serialize_content(@content) } }
      end
    end

    def analytics
      analytics = @content.content_analytic
      recent_sessions = @content.watch_sessions
                                .includes(:profile)
                                .order(started_at: :desc)
                                .limit(20)

      daily_watch_time = @content.watch_sessions
                                 .where("started_at >= ?", 30.days.ago)
                                 .group("DATE(started_at)")
                                 .sum(:duration_watched)
                                 .transform_values { |seconds| (seconds / 3600.0).round(2) }

      render json: {
        data: {
          content: @content.as_json.merge(like_count: @content.liking_profiles.count),
          analytics: analytics&.as_json || {
            total_views: 0,
            total_seconds_watched: 0,
            unique_profiles: 0,
            completion_rate: 0.0,
            avg_watch_percentage: 0.0,
            last_watched_at: nil
          },
          daily_watch_time: daily_watch_time.map { |date, hours| { x: date.to_s, y: hours } },
          recent_sessions: recent_sessions.map do |session|
            {
              id: session.id,
              profile_name: session.profile&.username,
              started_at: session.started_at,
              ended_at: session.ended_at,
              duration_watched: session.duration_watched,
              total_duration: session.total_duration,
              watch_percentage: session.watch_percentage,
              completed: session.completed,
              country_code: session.country_code
            }
          end
        }
      }
    end

    def create_season
      @season = @content.seasons.new(season_params)
      @season.position = @content.seasons.maximum(:position).to_i + 1

      if @season.save
        render json: { season: @season }, status: :created
      else
        render json: { errors: @season.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def update_season
      if @season.update(season_params)
        render json: { season: @season }, status: :ok
      else
        render json: { errors: @season.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def delete_season
      @season.destroy
      render json: { message: "Temporada eliminada con éxito" }, status: :ok
    end

    def create_episode
      @episode = @season.episodes.new(episode_params)
      @episode.position = @season.episodes.maximum(:position).to_i + 1

      if @episode.save
        thumb = params.dig(:episode, :thumbnail)
        process_episode_thumbnail(thumb) if thumb.present?
        render json: { episode: @episode }, status: :created
      else
        render json: { errors: @episode.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def episode_list
      @episodes = @season.episodes.order(position: :asc)

      respond_to do |format|
        format.html
        format.json { render json: { data: { episodes: serialize_episodes(@episodes) } } }
      end
    end

    def find_episodes_from_tmdb
      return render_error("TMDB API Key is not set") if SiteSetting.tmdb_api_key.blank?

      configure_tmdb_api

      tmdb_id = params[:tmdb_id].presence || @content.tmdb_id
      return render_error("No TMDB ID available") if tmdb_id.blank?

      api_key = SiteSetting.tmdb_api_key.strip
      language = SiteSetting.default_locale

      if params[:season_number].present?
        season_number = params[:season_number].to_i
        cache_key = ["tmdb", "tv", tmdb_id, "season", season_number].join(":")
        tmdb_data = Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
          url = "https://api.themoviedb.org/3/tv/#{tmdb_id}/season/#{season_number}?api_key=#{api_key}&language=#{language}"
          response = HTTParty.get(url)
          response.parsed_response
        end
        episodes = tmdb_data["episodes"] || []
      else
        all_episodes = []
        cache_key = ["tmdb", "tv", tmdb_id, "all_seasons"].join(":")
        tmdb_data = Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
          url = "https://api.themoviedb.org/3/tv/#{tmdb_id}?api_key=#{api_key}&language=#{language}"
          response = HTTParty.get(url)
          response.parsed_response
        end
        season_count = tmdb_data["number_of_seasons"] || 0

        (1..season_count).each do |sn|
          season_cache_key = ["tmdb", "tv", tmdb_id, "season", sn].join(":")
          season_data = Rails.cache.fetch(season_cache_key, expires_in: 10.minutes) do
            url = "https://api.themoviedb.org/3/tv/#{tmdb_id}/season/#{sn}?api_key=#{api_key}&language=#{language}"
            response = HTTParty.get(url)
            response.parsed_response
          end
          all_episodes.concat(season_data["episodes"] || [])
        end
        episodes = all_episodes
      end

      mapped_episodes = episodes.map do |ep|
        {
          tmdb_id: ep["id"],
          title: ep["name"],
          description: ep["overview"],
          thumbnail: ep["still_path"] ? "tmdb://#{ep['still_path'].sub(%r{^/}, '')}" : nil,
          air_date: ep["air_date"],
          episode_number: ep["episode_number"],
          season_number: ep["season_number"]
        }
      end

      existing_tmdb_ids = Episode.joins(:season).where(seasons: { content_id: @content.id }).where.not(tmdb_id: nil).pluck(:tmdb_id)
      mapped_episodes.reject! { |ep| existing_tmdb_ids.include?(ep[:tmdb_id]) }

      render json: { data: { episodes: mapped_episodes } }
    rescue StandardError => e
      render_error("Error fetching episodes: #{e.message}")
    end

    def reorder_episodes
      return head :bad_request unless params[:episode_order].present?

      reorder_records(@season.episodes, params[:episode_order])
      head :ok
    end

    def edit_episode
      respond_to do |format|
        format.html
        format.json do
          render json: {
            data: {
              episode: @episode.as_json.merge(
                thumbnail: @episode.thumbnail || @content.banner,
                video_sources: @episode.video_sources.as_json(only: %i[id url quality format storage_location status]),
                segments: @episode.segments.as_json(only: %i[id segment_type start_time end_time])
              )
            }
          }
        end
      end
    end

    def reorder_seasons
      return head :bad_request unless params[:season_order].present?

      reorder_records(@content.seasons, params[:season_order])
      render json: { message: "Temporadas reordenadas con éxito", status: :ok }
    end

    def delete_episode
      @episode.destroy
      render json: { message: "Episode deleted successfully", status: :ok }
    end

    def update_episode
      thumb = params.dig(:episode, :thumbnail)
      process_episode_thumbnail(thumb) if thumb.present?
      @episode.update(episode_params)
      render json: { message: "Episode updated successfully", status: :ok }
    end

    def update
      ActiveRecord::Base.transaction do
        handle_uploaded_images
        descriptor_keys = content_params.delete(:content_descriptor_keys)
        rating_code = content_params.delete(:content_rating_id)
        update_params = content_params.except(:banner, :cover, :logo, :localized_backdrops)
        # Resolve rating code to actual ContentRating ID
        if rating_code.present?
          rating = ContentRating.find_by(code: rating_code)
          update_params[:content_rating_id] = rating&.id
          update_params[:content_rating_code] = rating&.code
        else
          update_params[:content_rating_id] = nil
          update_params[:content_rating_code] = nil
        end
        @content.update!(update_params)
        lock_manual_metadata(update_params)
        assign_descriptors_from_keys(@content, descriptor_keys) if descriptor_keys
        audit_logger.log_content_update(@content)
        render json: { message: "Content updated successfully", status: :ok }
      end
    rescue ActiveRecord::RecordInvalid => e
      render json: { error: e.record.errors.full_messages.join(", ") }, status: :unprocessable_entity
    end

    def destroy
      audit_logger.log_content_delete(@content)
      @content.destroy
      render json: { message: "Content deleted successfully", status: :ok }
    end

    def sync_categories_from_tmdb
      if SiteSetting.tmdb_api_key.blank?
        return render json: { error: "TMDB API Key is not set" },
                      status: :unprocessable_entity
      end
      if @content.tmdb_id.blank?
        return render json: { error: "Content does not have a TMDB ID" },
                      status: :unprocessable_entity
      end
      unless SiteSetting.enable_category_auto_assignment
        return render json: { error: "Category auto-assignment is not enabled" },
                      status: :unprocessable_entity
      end

      configure_tmdb_api

      # Fetch content from TMDB using tmdb_id
      tmdb_data = if @content.content_type == "MOVIE"
                    Tmdb::Movie.detail(@content.tmdb_id)
                  elsif @content.content_type == "TVSHOW"
                    Tmdb::TV.detail(@content.tmdb_id)
                  else
                    return render json: { error: "Unsupported content type" }, status: :unprocessable_entity
                  end

      genre_ids = tmdb_data["genres"]&.map { |g| g["id"] } || []

      if genre_ids.empty?
        return render json: { message: "No genres found in TMDB for this content" }, status: :ok
      end

      # Map TMDB genre IDs to category IDs
      categories_by_tmdb_id = Category.where.not(tmdb_id: nil).pluck(:tmdb_id, :id).to_h
      category_ids = genre_ids.map { |tmdb_id| categories_by_tmdb_id[tmdb_id] }.compact

      if category_ids.empty?
        return render json: { message: "No matching categories found for TMDB genres" }, status: :ok
      end

      # Assign categories to content
      @content.category_ids = category_ids
      @content.save!

      render json: {
        message: "Categories synchronized successfully",
        assigned_count: category_ids.count,
        category_ids: category_ids
      }, status: :ok
    rescue Tmdb::Error => e
      render json: { error: "TMDB API error: #{e.message}" }, status: :unprocessable_entity
    rescue StandardError => e
      render json: { error: "An error occurred: #{e.message}" }, status: :unprocessable_entity
    end

    def sync_cast_from_tmdb
      if SiteSetting.tmdb_api_key.blank?
        return render json: { error: "TMDB API Key is not set" },
                      status: :unprocessable_entity
      end
      if @content.tmdb_id.blank?
        return render json: { error: "Content does not have a TMDB ID" },
                      status: :unprocessable_entity
      end

      configure_tmdb_api

      tmdb_cast = if @content.content_type == "MOVIE"
                    Tmdb::Movie.cast(@content.tmdb_id)
                  elsif @content.content_type == "TVSHOW"
                    Tmdb::TV.cast(@content.tmdb_id)
                  else
                    return render json: { error: "Unsupported content type" }, status: :unprocessable_entity
                  end

      if tmdb_cast.blank?
        return render json: { message: "No cast found in TMDB", assigned_count: 0 }, status: :ok
      end

      added = 0
      tmdb_cast.each do |person_data|
        next if person_data.id.blank?

        person = Person.find_or_initialize_by(tmdb_id: person_data.id)
        person.name = person_data.name || "Unknown"
        previous_profile_path = person.profile_path
        person.profile_path = person_data.profile_path.presence || person.profile_path
        person.known_for_department = person_data.known_for_department || "Acting"
        person.save! if person.changed?
        if person.profile_path.present? && person.profile_path != previous_profile_path
          TmdbAvatarFetcher.new(person).call(force: true)
        end

        cast_member = CastMember.find_or_initialize_by(content: @content, person: person)
        cast_member.character_name = person_data.character
        cast_member.order = person_data.order || 999
        cast_member.save!
        added += 1
      end

      render json: {
        message: "Cast synchronized successfully",
        assigned_count: added
      }, status: :ok
    rescue Tmdb::Error => e
      render json: { error: "TMDB API error: #{e.message}" }, status: :unprocessable_entity
    rescue StandardError => e
      render json: { error: "An error occurred: #{e.message}" }, status: :unprocessable_entity
    end

    # Añade una persona al reparto a mano: existente (person_id) o nueva (person[name]).
    def add_cast_member
      person = find_or_create_cast_person
      return if person.nil?

      cast_member = CastMember.find_or_initialize_by(content: @content, person: person)
      cast_member.character_name = params[:character_name].presence || cast_member.character_name
      cast_member.order = params[:order].presence || cast_member.order || 999
      cast_member.save!
      @content.lock_metadata!(:cast)
      @content.save! if @content.metadata_overrides_changed?

      render json: {
        message: "Cast member added",
        cast_member: {
          id: cast_member.id, person_id: person.id, character_name: cast_member.character_name,
          order: cast_member.order, name: person.name, profile_path: person.profile_path,
          avatar_url: person.avatar_url
        }
      }, status: :created
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    def remove_cast_member
      cast_member = @content.cast_members.find(params[:cast_member_id])
      tmdb_person_id = cast_member.person&.tmdb_id
      cast_member.destroy
      if tmdb_person_id.present?
        CastMemberExclusion.find_or_create_by!(content: @content, tmdb_person_id: tmdb_person_id)
      end
      render json: { message: "Cast member removed" }, status: :ok
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Cast member not found" }, status: :not_found
    end

    def find_or_create_cast_person
      if params[:person_id].present?
        Person.find(params[:person_id])
      elsif params.dig(:person, :name).present?
        attrs = params.require(:person).permit(
          :name, :known_for_department, :profile_path, :biography,
          :birthday, :deathday, :place_of_birth, :gender, :popularity
        )
        person = Person.new(attrs.merge(known_for_department: attrs[:known_for_department].presence || "Acting"))
        if person.save
          person
        else
          render json: { errors: person.errors.full_messages }, status: :unprocessable_entity
          nil
        end
      else
        render json: { error: "person_id or person[name] is required" }, status: :unprocessable_entity
        nil
      end
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Person not found" }, status: :not_found
      nil
    end

    # Marca como bloqueados los campos de metadatos editados a mano para que
    # el sync de TMDB no los pise (ver TmdbMetadataSyncService).
    def lock_manual_metadata(update_params)
      @content.lock_metadata!(:year) if update_params.key?(:year)
      @content.lock_metadata!(:categories) if update_params.key?(:category_ids)
      @content.lock_metadata!(:language) if update_params.key?(:original_language)
      @content.lock_metadata!(:country) if update_params.key?(:origin_country)
      @content.save! if @content.metadata_overrides_changed?
    end

    def sync_logo_from_tmdb
      if SiteSetting.tmdb_api_key.blank?
        return render json: { error: "TMDB API Key is not set" },
                      status: :unprocessable_entity
      end
      if @content.tmdb_id.blank?
        return render json: { error: "Content does not have a TMDB ID" },
                      status: :unprocessable_entity
      end

      TmdbLogoFetcher.new(@content).call
      render json: { message: "Logo sync queued successfully" }, status: :ok
    rescue StandardError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def sync_backdrop_from_tmdb
      return render_error("TMDB API Key is not set") if SiteSetting.tmdb_api_key.blank?
      return render_error("Content does not have a TMDB ID") if @content.tmdb_id.blank?

      locale = Locale.image_language_for(params[:locale])
      return render_error("Invalid locale") unless Locale.image_language?(locale)

      TmdbBackdropFetcher.new(@content, locale: locale).call
      render json: { message: "Backdrop sync queued successfully" }, status: :ok
    rescue StandardError => e
      render_error(e.message)
    end

    def delete_localized_backdrop
      locale = Locale.image_language_for(params[:locale])
      return render_error("Invalid locale") unless Locale.image_language?(locale)

      @content.image_variants.where(image_type: "backdrop", locale: locale).destroy_all

      store_dir = "uploads/content_images/content/#{@content.id}/banners/#{locale}"
      ImageStorageService.cleanup_dir(store_dir) if SiteSetting.storage_provider == "local"

      render json: { message: "Backdrop eliminado" }, status: :ok
    end

    def sync_rating_from_tmdb
      if SiteSetting.tmdb_api_key.blank?
        return render json: { error: "TMDB API Key is not set" },
                      status: :unprocessable_entity
      end
      if @content.tmdb_id.blank?
        return render json: { error: "Content does not have a TMDB ID" },
                      status: :unprocessable_entity
      end

      fetch_and_assign_content_rating(@content)

      if @content.content_rating
        locale = I18n.locale
        render json: {
          message: "Rating synced from TMDB",
          content_rating: @content.content_rating.as_json_with_locale(locale: locale)
        }, status: :ok
      else
        render json: { error: "No rating found in TMDB for this region" }, status: :unprocessable_entity
      end
    rescue StandardError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def index
      contents = Content.all

      # Server-side search
      if params[:q].present?
        query = "%#{params[:q]}%"
        contents = contents.where("title ILIKE ? OR description ILIKE ?", query, query)
      end

      # Server-side type filter
      if params[:content_type].present?
        contents = contents.where(content_type: params[:content_type])
      end

      # Server-side sort
      contents = case params[:sort]
                 when "oldest"
                   contents.order(created_at: :asc)
                 when "title"
                   contents.order(title: :asc)
                 else
                   contents.order(created_at: :desc)
                 end

      # Pagination
      page = (params[:page] || 1).to_i
      per_page = (params[:per_page] || 24).to_i.clamp(1, 100)
      total = contents.count

      contents = contents
                 .includes(:image_variants)
                 .offset((page - 1) * per_page)
                 .limit(per_page)

      items = contents.map do |content|
        {
          id: content.id,
          title: content.title,
          content_type: content.content_type,
          year: content.year,
          available: content.available,
          premium: content.premium,
          created_at: content.created_at,
          images: {
            poster: content.image_variants_for("poster", only: %w[original medium]),
            backdrop: content.image_variants_for("backdrop", only: %w[original medium]),
            localized_backdrop: content.image_variants_for("backdrop", only: %w[original medium], locale: I18n.locale)
          },
          banner: content.image_url_for("backdrop"),
          cover: content.image_url_for("poster")
        }
      end

      respond_to do |format|
        format.html
        format.json do
          render json: {
            data: items,
            meta: {
              total: total,
              page: page,
              per_page: per_page,
              total_pages: (total.to_f / per_page).ceil
            }
          }
        end
      end
    end

    private

    def audit_logger
      @audit_logger ||= StaffActionLogger.new(current_user)
    end

    def set_content
      @content = Content.includes(:seasons, :video_sources).find(params[:id])
    end

    def set_season
      @season = Season.find(params[:season_id])
      @content = @season.content
    end

    def set_episode
      @episode = Episode.find(params[:episode_id])
      @season = @episode.season
      @content = @season.content
    end

    def configure_tmdb_api
      api_key = SiteSetting.tmdb_api_key.strip
      Tmdb::Api.key(api_key)
      Tmdb::Api.language(SiteSetting.default_locale)
      Rails.logger.info("Using TMDB API Key: #{api_key}")
    end

    def fetch_and_assign_content_rating(content)
      api_key = SiteSetting.tmdb_api_key.strip
      language = SiteSetting.default_locale
      region = SiteSetting.content_rating_region.to_s.upcase.presence || "US"

      url = if content.content_type == "MOVIE"
              "https://api.themoviedb.org/3/movie/#{content.tmdb_id}?api_key=#{api_key}&language=#{language}&append_to_response=release_dates"
            else
              "https://api.themoviedb.org/3/tv/#{content.tmdb_id}?api_key=#{api_key}&language=#{language}&append_to_response=content_ratings"
            end

      cache_key = ["tmdb", "rating", content.content_type, content.tmdb_id, region].join(":")
      data = Rails.cache.fetch(cache_key, expires_in: 30.minutes) do
        response = HTTParty.get(url)
        response.parsed_response
      end

      certification = extract_certification(data, content.content_type, region)
      return unless certification

      rating = ContentRating.find_by(code: certification[:code]) ||
               ContentRating.find_by(code: certification[:code], system: certification[:system])
      return unless rating

      content.update!(
        content_rating: rating,
        content_rating_code: rating.code
      )
    end

    def extract_certification(data, content_type, region)
      if content_type == "MOVIE"
        release_dates = data.dig("release_dates", "results") || []
        country_dates = release_dates.find { |r| r["iso_3166_1"] == region }
        cert = country_dates&.dig("release_dates")&.find { |rd| rd["certification"].present? }
        return unless cert

        { code: cert["certification"], system: region }
      else
        ratings = data.dig("content_ratings", "results") || []
        country_rating = ratings.find { |r| r["iso_3166_1"] == region }
        cert_code = country_rating&.dig("rating")
        return if cert_code.blank?

        { code: cert_code, system: region }
      end
    end

    def assign_descriptors_from_keys(content, keys)
      return if keys.nil?

      descriptors = ContentDescriptor.where(key: keys)
      content.content_descriptors = descriptors
    end

    def fetch_tmdb_data(title)
      normalized_title = title.to_s.strip
      cache_key = ["tmdb", "search", "multi", SiteSetting.default_locale, normalized_title.downcase].join(":")

      Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
        Tmdb::Search.multi(normalized_title).table
      end
    end

    def map_tmdb_genres_to_categories(search_data)
      return {} unless SiteSetting.enable_category_auto_assignment

      # Get all categories with tmdb_id
      categories_by_tmdb_id = Category.where.not(tmdb_id: nil).pluck(:tmdb_id, :id).to_h

      mapping = {}
      search_data.each do |item|
        genre_ids = item["genre_ids"] || []
        category_ids = genre_ids.map { |tmdb_id| categories_by_tmdb_id[tmdb_id.to_i] }.compact
        mapping[item["id"]] = category_ids if category_ids.any?
      end

      mapping
    end

    def assign_categories_from_tmdb(tmdb_genre_ids)
      categories_by_tmdb_id = Category.where.not(tmdb_id: nil).pluck(:tmdb_id, :id).to_h
      category_ids = tmdb_genre_ids.map { |tmdb_id| categories_by_tmdb_id[tmdb_id.to_i] }.compact
      @content.category_ids = category_ids if category_ids.any?
    end

    def handle_uploaded_images
      banner_param = params[:content][:banner]
      cover_param = params[:content][:cover]
      logo_param = params[:content][:logo]
      process_image(:backdrop) if banner_param.is_a?(ActionDispatch::Http::UploadedFile) || banner_param.to_s.start_with?("tmdb://")
      process_image(:poster) if cover_param.is_a?(ActionDispatch::Http::UploadedFile) || cover_param.to_s.start_with?("tmdb://")
      process_image(:logo) if logo_param.is_a?(ActionDispatch::Http::UploadedFile) || logo_param.to_s.start_with?("tmdb://")

      localized = params[:content][:localized_backdrops] || {}
      Locale.image_languages.each do |locale|
        next if locale == Locale::NO_LANG

        value = localized[locale]
        process_localized_backdrop(locale, value) if value.present?
      end

      @content.save
    end

    def process_localized_backdrop(locale, value)
      temp_file = if value.is_a?(ActionDispatch::Http::UploadedFile)
                    save_temp_file(value)
                  elsif value.to_s.start_with?("tmdb://")
                    tmdb_path = value.sub("tmdb://", "")
                    download_to_temp_file("https://image.tmdb.org/t/p/original/#{tmdb_path}")
                  end

      return if temp_file.blank?

      ImageProcessingJob.perform_async("Content", @content.id, "backdrop", temp_file, locale)
    end

    def process_image(image_type)
      field_name = image_type_to_field(image_type)
      param_value = params[:content][field_name]

      if param_value.is_a?(ActionDispatch::Http::UploadedFile)
        temp_file = save_temp_file(param_value)
        ImageProcessingJob.perform_async("Content", @content.id, image_type.to_s, temp_file)
      elsif param_value.to_s.start_with?("tmdb://")
        download_tmdb_image(image_type, param_value)
      end
    end

    def download_tmdb_image(image_type, image_value)
      tmdb_id = image_value.sub("tmdb://", "")
      url = "https://image.tmdb.org/t/p/original/#{tmdb_id}"

      temp_file = download_to_temp_file(url)
      ImageProcessingJob.perform_async("Content", @content.id, image_type.to_s, temp_file)
    end

    def save_temp_file(uploaded_file)
      temp_dir = Rails.root.join("tmp", "uploads")
      FileUtils.mkdir_p(temp_dir)

      temp_file = File.join(temp_dir, "#{SecureRandom.uuid}_#{uploaded_file.original_filename}")
      File.binwrite(temp_file, uploaded_file.read)

      temp_file
    end

    def download_to_temp_file(url)
      temp_dir = Rails.root.join("tmp", "uploads")
      FileUtils.mkdir_p(temp_dir)

      ext = File.extname(URI.parse(url).path).delete(".")
      ext = "jpg" if ext.blank?

      temp_file = File.join(temp_dir, "#{SecureRandom.uuid}_downloaded_image.#{ext}")
      URI.open(url) do |downloaded_file|
        File.binwrite(temp_file, downloaded_file.read)
      end

      temp_file
    end

    def process_episode_thumbnail(thumb_param)
      if thumb_param.to_s.starts_with?("tmdb://")
        tmdb_path = thumb_param.sub("tmdb://", "")
        url = "https://image.tmdb.org/t/p/original/#{tmdb_path}"
        temp_file = download_to_temp_file(url)
      else
        temp_file = save_temp_file(thumb_param)
      end
      ImageProcessingJob.perform_async("Episode", @episode.id, "episode_thumbnail", temp_file)
    end

    def reorder_records(relation, order_array)
      ids = Array(order_array).map(&:to_s).reject(&:blank?).uniq
      return if ids.empty?

      quoted_ids = ids.map { |id| relation.connection.quote(id) }
      case_statement = quoted_ids.each_with_index.map { |id, index| "WHEN #{id} THEN #{index}" }.join(" ")

      relation.where(id: ids).update_all("position = CASE id::text #{case_statement} END")

      # update_all bypasses callbacks, so touch manually to invalidate stale? cache
      relation.first&.touch
    end

    def serialize_content(content)
      locale = I18n.locale
      content_data = content.as_json
      content_data[:upcoming_public] = content.upcoming_public

      content_data[:categories] = content.categories.map { |c| { id: c.id, name: c.name } }
      content_data[:category_ids] = content.category_ids

      content_data[:content_rating] = content.content_rating&.as_json_with_locale(locale: locale)
      content_data[:content_rating_id] = content.content_rating_id
      content_data[:content_descriptors] = content.content_descriptors.map { |d| d.as_json_with_locale(locale: locale) }
      content_data[:content_descriptor_ids] = content.content_descriptor_ids
      content_data[:advisory_text] = content.advisory_text(locale: locale)

      image_locales = Locale.enabled.filter_map { |entry| Locale.image_language_for(entry.code) }.uniq - [Locale::NO_LANG]
      localized = image_locales.index_with do |code|
        content.image_variants_for("backdrop", locale: code, exact_locale: true)
      end

      content_data[:images] = {
        poster: content.image_variants_for("poster"),
        backdrop: content.image_variants_for("backdrop"),
        localized_backdrop: content.image_variants_for("backdrop", locale: locale),
        localized_backdrops: localized,
        logo: content.image_variants_for("logo")
      }

      if content.content_type == "TVSHOW"
        seasons_data = content.seasons.order(position: :asc)
        content_data[:seasons] = seasons_data.map do |s|
          { id: s.id, title: s.title, description: s.description, position: s.position, tmdb_id: s.tmdb_id, episodes_count: s.episodes.count }
        end
      end

      if content.content_type == "MOVIE" && content.video_sources.content_sources.present?
        content_data[:video_sources] = content.video_sources.content_sources.map do |vs|
          { id: vs.id, url: vs.url, quality: vs.quality, storage_location: vs.storage_location }
        end
      end

      content_data[:trailer_video_sources] = content.video_sources.trailers.map do |vs|
        { id: vs.id, url: vs.url, quality: vs.quality, format: vs.format, storage_location: vs.storage_location }
      end

      content_data[:cast_members] = content.cast_members.includes(person: :image_variants).ordered.map do |cm|
        {
          id: cm.id,
          character_name: cm.character_name,
          order: cm.order,
          person: cm.person&.as_json
        }
      end

      content_data[:content_badges] = content.content_badges.ordered.map do |badge|
        {
          id: badge.id,
          badge_type: badge.badge_type,
          label: badge.label,
          icon: badge.icon,
          color: badge.color,
          expires_at: badge.expires_at,
          position: badge.position,
          active: badge.active
        }
      end

      content_data
    end

    def serialize_episodes(episodes)
      locale = I18n.locale
      episodes.map do |e|
        {
          id: e.id,
          title: e.title,
          description: e.description,
          thumbnail: e.thumbnail || @content.banner,
          position: e.position,
          content_rating: e.effective_content_rating&.as_json_with_locale(locale: locale),
          content_rating_id: e.content_rating_id,
          content_descriptors: e.content_descriptors.map { |d| d.as_json_with_locale(locale: locale) },
          content_descriptor_ids: e.content_descriptor_ids,
          advisory_text: e.advisory_text(locale: locale),
          images: {
            episode_thumbnail: e.image_variants_for("episode_thumbnail")
          }
        }
      end
    end

    def image_type_to_field(image_type)
      case image_type.to_s
      when "poster" then :cover
      when "backdrop" then :banner
      when "episode_thumbnail" then :thumbnail
      else image_type.to_sym
      end
    end

    def render_error(message)
      render json: { error: message }, status: :unprocessable_entity
    end

    def content_params
      params.require(:content).permit(
        :title, :description, :banner, :cover, :logo, :content_type, :year,
        :available, :premium, :tmdb_id, :trailer_url, :scheduled_launch_at,
        :upcoming_public,
        :content_rating_id,
        category_ids: [],
        content_descriptor_ids: [],
        content_descriptor_keys: [],
        localized_backdrops: %w[en es pt],
        content_badges_attributes: %i[id badge_type label icon color expires_at position active _destroy]
      )
    end

    def season_params
      params.require(:season).permit(:title, :description, :tmdb_id)
    end

    def episode_params
      params.require(:episode).permit(:title, :description, :thumbnail, :duration, :position, :premium, :tmdb_id,
                                      :content_rating_id, content_descriptor_ids: [])
    end
  end
end
