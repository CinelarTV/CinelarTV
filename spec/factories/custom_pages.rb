FactoryBot.define do
  factory :custom_page do
    sequence(:title) { |n| "Page #{n}" }
    sequence(:slug) { |n| "page-#{n}" }
    template { "<h1>Example page</h1>" }
    metadata { { "layout" => "default" } }
  end
end
