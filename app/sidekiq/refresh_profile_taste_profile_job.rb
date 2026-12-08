# frozen_string_literal: true

class RefreshProfileTasteProfileJob
  include Sidekiq::Job

  sidekiq_options queue: :subscriptions, retry: 2

  def perform(profile_id)
    profile = Profile.find_by(id: profile_id)
    return unless profile

    data = ProfileTasteService.new(profile).compute
    record = ProfileTasteProfile.find_or_initialize_by(profile_id: profile_id)
    record.update!(data: data, recalculated_at: Time.current)

    CinelarTV.cache.delete_matched("homepage/personal/#{profile_id}/*")
    CinelarTV.cache.delete_matched("homepage/banner_v2/*/#{profile_id}/*")
  rescue StandardError => e
    Rails.logger.error("[TasteProfile] Refresh failed for #{profile_id}: #{e.class} - #{e.message}")
    raise
  end
end
