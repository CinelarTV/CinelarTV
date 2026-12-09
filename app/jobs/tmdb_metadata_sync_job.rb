# frozen_string_literal: true

class TmdbMetadataSyncJob
  include Sidekiq::Job
  sidekiq_options queue: "default"

  def perform(content_id = nil, download_avatars = nil)
    service = TmdbMetadataSyncService.new(download_avatars: download_avatars)
    if content_id.present?
      content = Content.find_by(id: content_id)
      service.call(content) if content
    else
      service.call_all
    end
  end
end
