# frozen_string_literal: true

class Person < ApplicationRecord
  include Imageable

  TMDB_PROFILE_BASE = "https://image.tmdb.org/t/p"
  AVATAR_IMAGE_TYPE = "avatar"

  has_many :cast_members, dependent: :destroy
  has_many :contents, through: :cast_members

  validates :tmdb_id, uniqueness: true, allow_nil: true
  validates :name, presence: true
  validates :gender, inclusion: { in: [0, 1, 2, 3] }, allow_nil: true

  scope :manual, -> { where(tmdb_id: nil) }
  scope :from_tmdb, -> { where.not(tmdb_id: nil) }

  def self.with_avatar
    where(id: ImageVariant.where(imageable_type: "Person", image_type: AVATAR_IMAGE_TYPE).select(:imageable_id))
      .or(where.not(profile_path: [nil, ""]))
  end

  def self.search(term)
    return all if term.blank?

    where("unaccent(lower(name)) LIKE unaccent(?)", "%#{sanitize_sql_like(term.downcase)}%")
  end

  # Avatar gestionado localmente (ImageVariant) > ruta de TMDB.
  def avatar_url(size: "medium")
    local = image_url_for(AVATAR_IMAGE_TYPE, variant: size) ||
            image_url_for(AVATAR_IMAGE_TYPE)
    return local if local.present?

    tmdb_profile_url(size: "w342")
  end

  def tmdb_profile_url(size: "w185")
    return nil if profile_path.blank?
    return profile_path if profile_path.start_with?("http://", "https://")

    segment = profile_path.start_with?("/") ? profile_path : "/#{profile_path}"
    "#{TMDB_PROFILE_BASE}/#{size}#{segment}"
  end

  def manual?
    tmdb_id.blank?
  end

  def as_json(options = {})
    super(options.merge(only: %i[id tmdb_id name profile_path known_for_department
                                 biography birthday deathday place_of_birth gender popularity]))
      .merge("avatar_url" => avatar_url)
  end
end
