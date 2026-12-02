# frozen_string_literal: true

module Imageable
  extend ActiveSupport::Concern

  included do
    has_many :image_variants, as: :imageable, dependent: :destroy
  end

  # Get a specific image URL.
  # Uses preloaded image_variants when available (N+1 safe).
  #
  #   content.image_url_for("poster", variant: "thumbnail", format: "avif")
  #   content.image_url_for("backdrop")  # original webp, language-neutral by default
  #   content.image_url_for("backdrop", locale: "es-MX")  # falls back to es -> en -> no_lang
  #
  def image_url_for(image_type, variant: "original", format: "webp", locale: nil)
    candidates = image_variant_rows(image_type)

    locale_candidates(locale).each do |candidate|
      variant_row = candidates.find do |row|
        row.variant == variant.to_s && row.format == format.to_s && row.locale.to_s == candidate.to_s
      end
      return variant_row.url if variant_row
    end

    nil
  end

  # Get all variants for a given image type as a nested hash.
  # Uses preloaded image_variants when available (N+1 safe).
  #
  #   content.image_variants_for("poster")
  #   # => {
  #   #   "original"  => { "webp" => "https://..." },
  #   #   "thumbnail" => { "avif" => "https://...", "webp" => "https://..." },
  #   #   ...
  #   # }
  #
  def image_variants_for(image_type, only: nil, locale: nil, exact_locale: false)
    variants = image_variant_rows(image_type)

    candidates = exact_locale ? [locale.to_s] : locale_candidates(locale)
    chosen = []
    candidates.each do |candidate|
      chosen = variants.select { |row| row.locale.to_s == candidate.to_s }
      break if chosen.any?
    end

    grouped = chosen
              .sort_by(&:variant)
              .group_by(&:variant)
              .transform_values do |vars|
      vars.each_with_object({}) { |v, h| h[v.format] = v.url }
    end

    return grouped unless only

    grouped.slice(*Array(only).map(&:to_s))
  end

  # Returns the locale bucket that matched first for the given image type.
  # Useful to know whether a localized lookup used exact language artwork or a fallback.
  def image_variant_locale_for(image_type, locale: nil, exact_locale: false)
    variants = image_variant_rows(image_type)
    candidates = exact_locale ? [locale.to_s] : locale_candidates(locale)

    candidates.each do |candidate|
      return candidate.to_s if variants.any? { |row| row.locale.to_s == candidate.to_s }
    end

    nil
  end

  # Legacy accessor: poster original URL
  def poster_url
    image_url_for("poster")
  end

  # Legacy accessor: backdrop original URL
  def backdrop_url
    image_url_for("backdrop")
  end

  # Legacy accessor: logo original URL
  def logo_url
    image_url_for("logo")
  end

  # Delete all image variants for this model
  def destroy_all_images
    image_variants.destroy_all
  end

  private

  def image_variant_rows(image_type)
    if image_variants.loaded?
      image_variants.select { |row| row.image_type == image_type.to_s }
    else
      image_variants.where(image_type: image_type).to_a
    end
  end

  def locale_candidates(locale)
    return [Locale::NO_LANG] if locale.blank?

    Locale.image_fallback_chain(locale)
  end

  # Sync legacy columns after generating variants (neutral artwork only).
  def sync_legacy_columns(image_type, original_url, resized_url = nil, locale: Locale::NO_LANG)
    return unless locale.to_s == Locale::NO_LANG

    case image_type.to_s
    when "poster"
      self[:cover] = original_url
      self[:cover_resized] = resized_url if respond_to?(:cover_resized=)
    when "backdrop"
      self[:banner] = original_url
      self[:banner_resized] = resized_url if respond_to?(:banner_resized=)
    when "episode_thumbnail"
      self[:thumbnail] = original_url
      self[:thumbnail_resized] = resized_url if respond_to?(:thumbnail_resized=)
    end
  end
end
