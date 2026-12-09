# frozen_string_literal: true

namespace :tmdb do
  desc "Sync metadata from TMDB (year, language, country, genres, cast). " \
       "DRY_RUN=1 to preview, LIMIT=n to cap, ONLY_MISSING=1 to only fill gaps."
  task sync_metadata: :environment do
    dry_run = ENV["DRY_RUN"] == "1"
    scope = Content.where.not(tmdb_id: nil)
    if ENV["ONLY_MISSING"] == "1"
      scope = scope.where("year IS NULL OR original_language IS NULL OR origin_country IS NULL OR metadata_synced_at IS NULL")
    end
    if ENV["LIMIT"].present?
      scope = scope.limit(ENV["LIMIT"].to_i)
    end

    download_avatars = ENV["DOWNLOAD_AVATARS"] == "1"
    results = TmdbMetadataSyncService.new(dry_run: dry_run, download_avatars: download_avatars).call_all(scope)
    results.each do |r|
      if r.error?
        puts "ERROR #{r.content.title}: #{r.error}"
      elsif r.skipped?
        puts "SKIP  #{r.content.title} (#{r.skipped_reason}) locks=#{r.locked_fields.join(',')}"
      else
        puts "SYNC  #{r.content.title}: year=#{r.year.inspect} lang=#{r.original_language.inspect} " \
             "country=#{r.origin_country.inspect} cats+=#{r.category_ids_added.size} " \
             "cast+=#{r.cast_added} skip=#{r.cast_skipped_existing}/#{r.cast_skipped_excluded} " \
             "dup=#{r.possible_duplicate_people.join(';')}"
      end
    end
    puts "Done: #{results.size} contents (dry_run=#{dry_run})"
  end

  desc "Queue TMDB profile photo downloads for people without a local avatar. LIMIT=n to cap."
  task sync_avatars: :environment do
    scope = Person.where.not(profile_path: [nil, ""])
    scope = scope.where.not(id: ImageVariant.where(imageable_type: "Person",
                                                   image_type: "avatar").select(:imageable_id))
    scope = scope.limit(ENV["LIMIT"].to_i) if ENV["LIMIT"].present?

    count = 0
    scope.find_each do |person|
      TmdbAvatarSyncJob.perform_async(person.id)
      count += 1
    end
    puts "Queued avatar downloads: #{count}"
  end
end
