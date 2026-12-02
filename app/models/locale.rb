# frozen_string_literal: true

# Registry of locales supported by CinelarTV.
#
# A locale has three different "language" identities:
#   * code               - canonical IETF tag used by users, I18n and the API
#   * metadata_language  - sent to TMDB as `language=` (titles/overviews support regions)
#   * image_language     - ISO 639-1 tag for TMDB images (regions not supported there)
#
class Locale
  NO_LANG = "no_lang"
  TMDB_NO_LANG = "xx"
  REGISTRY_PATH = Rails.root.join("config", "locales_registry.yml")

  Entry = Struct.new(:code, :name, :metadata_language, :image_language, :fallbacks, :enabled, keyword_init: true)

  class << self
    def registry
      @registry ||= load_registry
    end

    def reload!
      @registry = load_registry
    end

    def all
      registry.values
    end

    def enabled
      all.select(&:enabled)
    end

    def enabled_codes
      enabled.map(&:code)
    end

    def selectable
      enabled.reject { |entry| entry.code == NO_LANG }
    end

    def image_languages
      (all.map(&:image_language) + [NO_LANG]).uniq
    end

    def find(code)
      return nil if code.blank?

      normalized = normalize(code)
      registry[normalized] if normalized
    end

    # Accepts both `es-MX` and `es_MX`, and is case-insensitive.
    def normalize(code)
      raw = code.to_s.strip.tr("_", "-")
      return nil if raw.empty?

      registry.keys.find { |key| key.casecmp?(raw) } || raw
    end

    def normalized_code(code)
      find(code)&.code || normalize(code)
    end

    def metadata_language_for(code)
      return TMDB_NO_LANG if code.to_s == NO_LANG

      entry = find(code)
      entry&.metadata_language.presence || normalize(code).to_s.split("-").first
    end

    def image_language_for(code)
      return NO_LANG if code.to_s == NO_LANG

      entry = find(code)
      return entry.image_language if entry&.image_language.present?

      normalize(code).to_s.split("-").first || NO_LANG
    end

    def image_language?(code)
      image_languages.include?(code.to_s)
    end

    # Image lookup order: requested locale -> its fallbacks -> site default -> en -> neutral.
    def image_fallback_chain(code, include_default: true)
      entry = find(code)
      chain = [image_language_for(code)]
      chain.concat(Array(entry&.fallbacks).map { |fallback| image_language_for(fallback) })
      chain << image_language_for(SiteSetting.default_locale) if include_default
      chain << "en"
      chain << NO_LANG
      chain.uniq
    end

    def translation_chain(code)
      entry = find(code)
      chain = [normalized_code(code).to_s]
      chain.concat(Array(entry&.fallbacks).map(&:to_s))
      chain << "en"
      chain.uniq
    end

    def translate(translations, locale, fallback)
      translations ||= {}
      translation_chain(locale).each do |code|
        value = translations[code]
        return value if value.present?
      end
      fallback
    end

    private

    def load_registry
      data = YAML.load_file(REGISTRY_PATH) || {}
      data.each_with_object({}) do |(code, options), result|
        options ||= {}
        result[code] = Entry.new(
          code: code,
          name: options["name"].presence || code,
          metadata_language: options["metadata_language"].presence || code,
          image_language: options["image_language"].presence || code.to_s.split("-").first,
          fallbacks: Array(options["fallbacks"]),
          enabled: options["enabled"] == true
        )
      end
    end
  end
end
