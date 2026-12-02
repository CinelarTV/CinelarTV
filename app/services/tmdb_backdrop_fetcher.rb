# frozen_string_literal: true

require "open-uri"

# Fetches a backdrop that already has burned-in text in a given language.
# TMDB image languages are ISO-639-1 only (regional variants are not supported
# for images yet), so `locale` is mapped through Locale.image_language_for.
class TmdbBackdropFetcher
  TMDB_IMAGE_BASE = "https://image.tmdb.org/t/p/original"

  def initialize(content, locale: Locale::NO_LANG)
    @content = content
    @locale = Locale.image_language_for(locale)
  end

  def call
    return if @content.tmdb_id.blank?
    return if SiteSetting.tmdb_api_key.blank?

    backdrop_path = fetch_backdrop_path
    return unless backdrop_path

    temp_file = download_backdrop(backdrop_path)
    return unless temp_file

    ImageProcessingJob.perform_async("Content", @content.id, "backdrop", temp_file, @locale)
  end

  private

  def fetch_backdrop_path
    url = "#{images_endpoint}?api_key=#{api_key}&include_image_language=#{include_language}"
    data = HTTParty.get(url).parsed_response

    backdrops = Array(data&.dig("backdrops"))
    candidates = if @locale == Locale::NO_LANG
                   backdrops.select { |backdrop| backdrop["iso_639_1"].nil? }
                 else
                   backdrops.select { |backdrop| backdrop["iso_639_1"] == @locale }
                 end

    candidates.select { |backdrop| backdrop["file_path"].present? }
              .max_by { |backdrop| backdrop["vote_count"].to_i }
              &.dig("file_path")
  rescue StandardError => e
    Rails.logger.warn("TmdbBackdropFetcher: failed to fetch images for content #{@content.id}: #{e.message}")
    nil
  end

  def include_language
    @locale == Locale::NO_LANG ? "null" : @locale
  end

  def api_key
    SiteSetting.tmdb_api_key.strip
  end

  def images_endpoint
    kind = @content.content_type == "MOVIE" ? "movie" : "tv"
    "https://api.themoviedb.org/3/#{kind}/#{@content.tmdb_id}/images"
  end

  def download_backdrop(file_path)
    url = "#{TMDB_IMAGE_BASE}#{file_path}"
    temp_dir = Rails.root.join("tmp", "uploads")
    FileUtils.mkdir_p(temp_dir)

    ext = File.extname(file_path).delete(".")
    ext = "jpg" if ext.blank?

    temp_file = File.join(temp_dir, "#{SecureRandom.uuid}_backdrop_#{@locale}.#{ext}")
    URI.open(url) do |downloaded_file|
      File.binwrite(temp_file, downloaded_file.read)
    end

    temp_file
  rescue StandardError => e
    Rails.logger.warn("TmdbBackdropFetcher: failed to download backdrop for content #{@content.id}: #{e.message}")
    nil
  end
end
