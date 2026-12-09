# frozen_string_literal: true

# Descarga la foto de perfil de TMDB de una persona y la procesa como
# avatar local (ImageVariant tipo "avatar"), igual que logos/backdrops de Content.
class TmdbAvatarFetcher
  TMDB_IMAGE_BASE = "https://image.tmdb.org/t/p/original"

  def initialize(person)
    @person = person
  end

  def call(force: false)
    return false if @person.profile_path.blank?
    return false if !force && @person.image_variants.where(image_type: Person::AVATAR_IMAGE_TYPE).exists?

    temp_file = download_profile_image
    return false unless temp_file

    ImageProcessingJob.perform_async("Person", @person.id, Person::AVATAR_IMAGE_TYPE, temp_file)
    true
  rescue StandardError => e
    Rails.logger.warn("TmdbAvatarFetcher: failed for person #{@person.id}: #{e.message}")
    false
  end

  private

  def download_profile_image
    path = @person.profile_path
    url = profile_image_url(path)
    return nil if url.blank?

    temp_dir = Rails.root.join("tmp", "uploads")
    FileUtils.mkdir_p(temp_dir)

    ext = File.extname(URI.parse(url).path).delete(".")
    ext = "jpg" if ext.blank?

    response = HTTParty.get(url)
    return nil unless response.success?

    temp_file = File.join(temp_dir, "#{SecureRandom.uuid}_person_avatar.#{ext}")
    File.binwrite(temp_file, response.body)
    temp_file
  end

  def profile_image_url(path)
    return path if path.start_with?("http://", "https://")

    segment = path.start_with?("/") ? path : "/#{path}"
    "#{TMDB_IMAGE_BASE}#{segment}"
  end
end
