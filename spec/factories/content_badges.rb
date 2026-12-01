# frozen_string_literal: true

FactoryBot.define do
  factory :content_badge do
    content
    badge_type { "programming" }
    label { "Nuevo" }
    icon { nil }
    color { nil }
    position { 0 }
    active { true }
    expires_at { nil }
  end
end
