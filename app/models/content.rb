# frozen_string_literal: true

class Content < ApplicationRecord
  include Videoable
  include Segmenteable
  include Imageable
  include SimpleRecommender::Recommendable

  attribute :available, :boolean, default: false
  attribute :tmdb_id, :string

  has_many :content_categories
  has_many :categories, through: :content_categories
  has_many :reproductions, dependent: :destroy
  has_many :watch_sessions, dependent: :destroy
  has_one :content_analytic, dependent: :destroy
  has_many :content_badges, -> { order(:position) }, dependent: :destroy
  accepts_nested_attributes_for :content_badges, allow_destroy: true

  belongs_to :content_rating, optional: true
  has_many :content_content_descriptors, dependent: :destroy
  has_many :content_descriptors, through: :content_content_descriptors

  def as_json(options = {})
    super(options.merge(only: %i[id title description banner cover content_type year available premium trailer_url
                                 tmdb_id scheduled_launch_at original_language origin_country
                                 metadata_synced_at manual_metadata metadata_overrides]))
  end

  # Campos que el admin editó a mano: el sync de TMDB no debe pisarlos.
  METADATA_OVERRIDE_FIELDS = %w[year categories cast language country].freeze

  def metadata_locked?(field)
    manual_metadata? || (metadata_overrides || {})[field.to_s].present?
  end

  def lock_metadata!(field)
    field = field.to_s
    return if METADATA_OVERRIDE_FIELDS.exclude?(field)

    self.metadata_overrides = (metadata_overrides || {}).merge(field => true)
  end

  has_many :seasons, dependent: :destroy
  has_many :cast_members, dependent: :destroy
  has_many :cast_member_exclusions, dependent: :destroy
  has_many :people, through: :cast_members
  has_many :continue_watchings, dependent: :destroy
  has_and_belongs_to_many :liking_profiles, class_name: "Profile", join_table: "likes"
  has_and_belongs_to_many :disliking_profiles, class_name: "Profile", join_table: "dislikes"

  similar_by :liking_profiles

  # Similitud combinada: género manda, luego reparto, luego co-likes.
  SIMILARITY_SOURCES = [
    { assoc: :categories, weight: 0.4 },
    { assoc: :people, weight: 0.35 },
    { assoc: :liking_profiles, weight: 0.25 }
  ].freeze

  def similar_items(n_results: 10)
    Rails.cache.fetch("similar/v2/#{id}/#{updated_at.to_i}", expires_in: 6.hours) do
      combined_similar_items(SIMILARITY_SOURCES, n_results: n_results)
    end
  end

  enum :content_type, { TVSHOW: "TVSHOW", MOVIE: "MOVIE" }

  validates :title, presence: true
  validates :content_type, presence: true
  validates :year, numericality: { only_integer: true }, allow_nil: true
  validates :scheduled_launch_at, presence: true, if: -> { scheduled_launch_at.present? }
  validate :trailer_url_must_be_video, if: :trailer_url?
  validate :scheduled_launch_at_must_be_future, on: :update

  has_many :trailer_video_sources, -> { trailers }, class_name: "VideoSource", as: :videoable

  scope :available, -> { where(available: true).launched_or_unscheduled }
  scope :premium, -> { where(premium: true) }
  scope :free, -> { where(premium: false) }

  scope :launched_or_unscheduled, -> {
    where("scheduled_launch_at IS NULL OR scheduled_launch_at <= ?", Time.current)
  }

  scope :scheduled_pending, -> {
    where("scheduled_launch_at IS NOT NULL AND scheduled_launch_at > ? AND available = false", Time.current)
  }

  # Estrenos que el administrador ha decidido mostrar públicamente antes de publicarlos.
  scope :public_upcoming, -> {
    where(upcoming_public: true)
      .where("scheduled_launch_at > ?", Time.current)
      .order(:scheduled_launch_at)
  }

  scope :added_recently, lambda {
    available
      .where("created_at > ?", 3.weeks.ago)
      .order(created_at: :desc)
      .limit(15)
  }

  scope :new_this_week, lambda {
    available
      .where("created_at > ?", 1.week.ago)
      .order(created_at: :desc)
      .limit(15)
  }

  scope :trending, lambda { |limit = 15|
    joins(:reproductions)
      .available
      .where("reproductions.played_at > ?", 7.days.ago)
      .group("contents.id")
      .order(Arel.sql("COUNT(reproductions.id) DESC"))
      .limit(limit)
  }

  scope :banner_content, lambda {
    where.not(banner: nil).order("RANDOM()").limit(5)
  }

  scope :by_type, ->(type) { where(content_type: type) }

  scope :most_viewed, lambda { |limit = 15|
    left_joins(:content_analytic)
      .available
      .order(Arel.sql("COALESCE(content_analytics.total_views, 0) DESC"))
      .limit(limit)
  }

  scope :most_liked, lambda { |limit = 15|
    left_joins(:liking_profiles)
      .available
      .group("contents.id")
      .order(Arel.sql("COUNT(likes.profile_id) DESC"))
      .limit(limit)
  }

  scope :by_category_id, lambda { |category_id, limit = 10|
    joins(:content_categories)
      .available
      .where(content_categories: { category_id: category_id })
      .limit(limit)
  }

  before_destroy :cleanup_images
  after_commit :clear_global_sections_cache, if: lambda {
    saved_change_to_available? || saved_change_to_created_at? ||
      saved_change_to_scheduled_launch_at? || saved_change_to_upcoming_public?
  }
  before_validation :normalize_upcoming_public
  after_save :update_search_data, if: -> { saved_change_to_title? || saved_change_to_description? }

  def effective_content_rating
    content_rating || rating_from_first_episode
  end

  # Badge efectivo del contenido: el manual tiene prioridad; si no hay,
  # se resuelve el badge automático (mejor valorado, tendencias, etc.).
  def active_badge
    content_badges.active.ordered.first
  end

  def resolved_badge
    active_badge || ContentBadgeService.badge_for(self)
  end

  # Hash listo para serializar (mismo contrato que ContentSerializer#content_badge).
  def content_badge_data
    badge = resolved_badge
    return nil unless badge
    return badge if badge.is_a?(Hash)

    {
      key: badge.badge_type,
      badge_type: badge.badge_type,
      label: badge.label,
      icon: badge.icon,
      color: badge.color,
      source: "manual"
    }
  end

  def effective_descriptors(locale: I18n.locale)
    own = content_descriptors.to_a
    if own.empty? && content_type == "TVSHOW"
      episode_ids = Episode.joins(:season).where(seasons: { content_id: id }).pluck(:id)
      own = ContentDescriptor.joins(:episode_content_descriptors)
                             .where(episode_content_descriptors: { episode_id: episode_ids })
                             .distinct.to_a
    end
    own
  end

  def advisory_text(locale: I18n.locale)
    rc = effective_content_rating
    return nil unless rc

    descriptor_names = effective_descriptors(locale: locale).map { |d| d.name_for(locale) }.first(3)
    text = rc.name_for(locale)
    text += " \u00b7 #{descriptor_names.join(', ')}" if descriptor_names.any?
    text
  end

  # Legacy accessors (backward compat, read from image_variants)
  def banner
    backdrop_url
  end

  def cover
    poster_url
  end

  def banner_resized
    image_url_for("backdrop", variant: "medium")
  end

  def cover_resized
    image_url_for("poster", variant: "medium")
  end

  def update_categories(category_ids)
    self.category_ids = category_ids
  end

  def self.publish_scheduled!
    where("scheduled_launch_at IS NOT NULL AND scheduled_launch_at <= ?", Time.current)
      .update_all(available: true, scheduled_launch_at: nil, upcoming_public: false)
  end

  def scheduled?
    scheduled_launch_at.present? && scheduled_launch_at > Time.current && !available?
  end

  private

  # Un contenido ya publicado (o sin fecha futura) no puede figurar como próximo.
  def normalize_upcoming_public
    self.upcoming_public = false unless scheduled_launch_at.present? && scheduled_launch_at > Time.current
  end

  def rating_from_first_episode
    return unless content_type == "TVSHOW"

    Episode.joins(:season)
           .where(seasons: { content_id: id })
           .includes(:content_rating)
           .order(:position)
           .first&.content_rating
  end

  def scheduled_launch_at_must_be_future
    return if scheduled_launch_at.blank?

    errors.add(:scheduled_launch_at, "must be in the future") if scheduled_launch_at <= Time.current
  end

  def trailer_url_must_be_video
    return unless trailer_url.present?
    return if trailer_url.match?(/\.(mp4|m3u8|webm)(\?.*)?\z/i)

    errors.add(:trailer_url, "must be a direct video URL (.mp4, .m3u8, or .webm)")
  end

  def cleanup_images
    destroy_all_images
  end

  def clear_global_sections_cache
    CinelarTV.cache.delete("homepage/global_sections")
    ContentBadgeService.invalidate!
  end

  def update_search_data
    Content.where(id: id).update_all(<<~SQL.squish)
      search_data = setweight(to_tsvector('simple', immutable_unaccent(coalesce(title, ''))), 'A') ||
                    setweight(to_tsvector('simple', immutable_unaccent(coalesce(description, ''))), 'B')
    SQL
  end
end
