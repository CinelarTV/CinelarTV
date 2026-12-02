FactoryBot.define do
  factory :video_source do
    sequence(:url) { |n| "https://example.com/video-#{n}.mp4" }
    quality { "360" }
    format { "mp4" }
    storage_location { "local" }
    trailer { false }
    association :videoable, factory: :content
  end
end
