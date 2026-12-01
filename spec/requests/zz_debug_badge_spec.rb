# frozen_string_literal: true

require "rails_helper"

RSpec.describe "DEBUG", type: :request do
  before do
    Rails.cache.clear
    allow(SiteSetting).to receive(:waiting_on_first_user).and_return(false)
  end

  it "search" do
    content = create(:content, title: "The Matrix", content_type: "MOVIE", available: true)
    create(:content_badge, content: content, label: "Estreno", badge_type: "availability")
    puts "content_id=#{content.id} search_data_present=#{content.reload.search_data.present?}"
    get "/search.json", params: { query: "Matrix" }
    puts "status=#{response.status}"
    puts "body=#{response.body[0, 1500]}"
    puts "manual as_json=#{content.as_json(only: %i[id title], methods: [:available]).merge('content_badge' => content.content_badge_data).inspect}"
    arr = [content].map { |c| c.as_json(only: %i[id title], methods: [:available]).merge("content_badge" => c.content_badge_data) }
    puts "array=#{arr.to_json}"
  end

  it "show" do
    content = create(:content, title: "Badge detail", available: true)
    get "/contents/#{content.id}.json"
    puts "status=#{response.status}"
    puts "body=#{response.body[0, 2000]}"
  end
end