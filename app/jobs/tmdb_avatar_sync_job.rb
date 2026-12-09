# frozen_string_literal: true

class TmdbAvatarSyncJob
  include Sidekiq::Job
  sidekiq_options queue: "default"

  def perform(person_id)
    person = Person.find_by(id: person_id)
    return unless person

    TmdbAvatarFetcher.new(person).call(force: true)
  end
end
