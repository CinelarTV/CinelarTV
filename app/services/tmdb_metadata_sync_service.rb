# frozen_string_literal: true

# Sincroniza metadatos desde TMDB (año, idioma, país, géneros y reparto)
# respetando los bloqueos manuales del admin:
# - contents.manual_metadata desactiva por completo el sync del contenido.
# - contents.metadata_overrides bloquea campos concretos editados a mano.
# - Los géneros y el reparto se añaden (union), nunca se borran asignaciones manuales.
# - Las personas excluidas manualmente (cast_member_exclusions) no se reañaden.
class TmdbMetadataSyncService
  MAX_CAST_MEMBERS = 20

  Result = Struct.new(
    :content, :skipped_reason, :locked_fields, :year, :original_language, :origin_country,
    :category_ids_added, :cast_added, :cast_skipped_existing, :cast_skipped_excluded,
    :possible_duplicate_people, :error,
    keyword_init: true
  ) do
    def skipped?
      skipped_reason.present?
    end

    def error?
      error.present?
    end
  end

  def initialize(dry_run: false, max_cast: MAX_CAST_MEMBERS, download_avatars: false)
    @dry_run = dry_run
    @max_cast = max_cast
    @download_avatars = download_avatars
  end

  def call(content)
    result = Result.new(content: content, locked_fields: locked_fields_for(content),
                        category_ids_added: [], cast_added: 0, cast_skipped_existing: 0,
                        cast_skipped_excluded: 0, possible_duplicate_people: [])
    return result.tap { |r| r.skipped_reason = "manual_metadata" } if content.manual_metadata?
    return result.tap { |r| r.skipped_reason = "missing_tmdb_id" } if content.tmdb_id.blank?

    configure_api
    detail = fetch_detail(content)
    apply_detail(content, detail, result)
    apply_categories(content, detail, result)
    apply_cast(content, result)
    content.metadata_synced_at = Time.current unless @dry_run
    content.save! if content.changed? && !@dry_run
    result
  rescue StandardError => e
    Rails.logger.warn("[TmdbSync] #{content.title}: #{e.class} - #{e.message}")
    result&.tap { |r| r.error = "#{e.class}: #{e.message}" } || Result.new(content: content, error: e.message)
  end

  def call_all(scope = Content.where.not(tmdb_id: nil))
    scope.find_each.map { |content| call(content) }
  end

  private

  def locked_fields_for(content)
    fields = []
    fields << "year" if content.metadata_locked?(:year)
    fields << "categories" if content.metadata_locked?(:categories)
    fields << "cast" if content.metadata_locked?(:cast)
    fields << "language" if content.metadata_locked?(:language)
    fields << "country" if content.metadata_locked?(:country)
    fields
  end

  def configure_api
    return if SiteSetting.tmdb_api_key.blank?

    Tmdb::Api.key(SiteSetting.tmdb_api_key.strip)
    Tmdb::Api.language(SiteSetting.default_locale)
  end

  def fetch_detail(content)
    if content.content_type == "MOVIE"
      Tmdb::Movie.detail(content.tmdb_id.to_i)
    else
      Tmdb::TV.detail(content.tmdb_id.to_i)
    end
  end

  def fetch_cast(content)
    if content.content_type == "MOVIE"
      Tmdb::Movie.cast(content.tmdb_id.to_i)
    else
      Tmdb::TV.cast(content.tmdb_id.to_i)
    end
  end

  def apply_detail(content, detail, result)
    unless content.metadata_locked?(:year) || content.year.present?
      year = extract_year(detail)
      if year
        result.year = year
        content.year = year unless @dry_run
      end
    end

    unless content.metadata_locked?(:language) || content.original_language.present?
      language = detail["original_language"].presence
      if language
        result.original_language = language
        content.original_language = language unless @dry_run
      end
    end

    return if content.metadata_locked?(:country) || content.origin_country.present?

    country = extract_country(content, detail)
    return unless country

    result.origin_country = country
    content.origin_country = country unless @dry_run
  end

  def extract_year(detail)
    date = detail["release_date"].presence || detail["first_air_date"].presence
    return nil if date.blank?

    date.to_s[/\A(\d{4})/, 1]&.to_i
  end

  def extract_country(content, detail)
    if content.content_type == "MOVIE"
      detail.dig("production_countries", 0, "iso_3166_1").presence
    else
      detail["origin_country"]&.first.presence
    end
  end

  def apply_categories(content, detail, result)
    return if content.metadata_locked?(:categories)

    genre_ids = Array(detail["genres"]).map { |g| g["id"] }.compact
    return if genre_ids.empty?

    mapped_ids = map_genres(content, genre_ids)
    existing_ids = content.category_ids
    new_ids = (mapped_ids - existing_ids).uniq
    result.category_ids_added = new_ids
    content.category_ids = existing_ids | new_ids unless @dry_run
  end

  # TMDB usa namespaces distintos para cine y TV:
  # "Action & Adventure" y "Sci-Fi & Fantasy" son géneros de TV.
  # Mapeamos cada id de TMDB a la(s) categoría(s) canónicas locales.
  def map_genres(content, genre_ids)
    categories_by_tmdb = Category.where(tmdb_id: genre_ids).index_by { |c| c.tmdb_id.to_i }
    genre_ids.flat_map do |tmdb_id|
      category = categories_by_tmdb[tmdb_id.to_i]
      next [] if category.nil?

      expanded_ids_for(category, content.content_type) { |cat_id| cat_id }
    end.uniq
  end

  def expanded_ids_for(category, _content_type)
    # Expansiones especiales por nombre canónico (ver taxonomía).
    case category.name.to_s.strip.downcase
    when "action & adventure"
      ids_for_names(%w[Acción Aventura])
    when "sci-fi & fantasy"
      ids_for_names(["Ciencia ficción", "Fantasía"])
    when "soap"
      ids_for_names(%w[Drama])
    when "kids"
      ids_for_names(%w[Familia])
    when "película de tv", "tv movie"
      []
    else
      [category.id]
    end
  end

  def ids_for_names(names)
    by_lower_name = Category.where("LOWER(name) IN (?)", names.map(&:downcase)).index_by { |c| c.name.downcase }
    names.filter_map { |name| by_lower_name[name.downcase]&.id }
  end

  def apply_cast(content, result)
    return if content.metadata_locked?(:cast)

    tmdb_cast = Array(fetch_cast(content)).first(@max_cast)
    return if tmdb_cast.empty?

    excluded_ids = content.cast_member_exclusions.pluck(:tmdb_person_id).to_set(&:to_s)
    existing_person_ids = CastMember.where(content_id: content.id).joins(:person)
                                    .pluck("people.tmdb_id").to_set(&:to_s)
    existing_names = content.people.pluck(:name).to_set { |n| n.to_s.downcase.strip }

    context = {
      result: result, excluded_ids: excluded_ids,
      existing_person_ids: existing_person_ids, existing_names: existing_names
    }
    tmdb_cast.each do |person_data|
      sync_cast_person(content, person_data, context)
    end
  end

  def sync_cast_person(content, person_data, context)
    result = context[:result]
    excluded_ids = context[:excluded_ids]
    existing_person_ids = context[:existing_person_ids]
    existing_names = context[:existing_names]
    return if person_data.id.blank?

    if excluded_ids.include?(person_data.id.to_s)
      result.cast_skipped_excluded += 1
      return
    end
    if existing_person_ids.include?(person_data.id.to_s)
      result.cast_skipped_existing += 1
      return
    end

    name = person_data.name.to_s
    result.possible_duplicate_people << name if existing_names.include?(name.downcase.strip)
    result.cast_added += 1
    return if @dry_run

    person = upsert_person(person_data, name)
    cast_member = CastMember.find_or_initialize_by(content: content, person: person)
    cast_member.character_name = person_data.character
    cast_member.order = person_data.order || 999
    cast_member.save!
  end

  def upsert_person(person_data, name)
    person = Person.find_or_initialize_by(tmdb_id: person_data.id)
    person.name = name.presence || "Unknown"
    previous_profile_path = person.profile_path
    person.profile_path = person_data.profile_path.presence || person.profile_path
    person.known_for_department = person_data.known_for_department || "Acting"
    person.save! if person.changed?
    if @download_avatars && person.profile_path.present? && person.profile_path != previous_profile_path
      TmdbAvatarFetcher.new(person).call(force: true)
    end
    person
  end
end
