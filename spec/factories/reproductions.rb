# frozen_string_literal: true

FactoryBot.define do
  factory :reproduction do
    profile
    content
    played_at { Time.current }
    country_code { "ES" }
  end
end
