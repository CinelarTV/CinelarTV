# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Catalog content badges", type: :request do
  before do
    Rails.cache.clear
    allow(SiteSetting).to receive(:waiting_on_first_user).and_return(false)
  end

  after { Rails.cache.clear }

  describe "GET /explore.json" do
    it "includes the upcoming section only for content marked by admins" do
      allow(SiteSetting).to receive(:enable_upcoming_section).and_return(true)
      marked = create(:content, title: "Marked premiere", available: false,
                                scheduled_launch_at: 2.days.from_now, upcoming_public: true)
      unmarked = create(:content, title: "Hidden premiere", available: false,
                                  scheduled_launch_at: 2.days.from_now)

      get "/explore.json", headers: { "HTTP_USER_AGENT" => "RSpec" }

      expect(response).to have_http_status(:success)
      sections = JSON.parse(response.body)["content"]
      section = sections.find { |s| s["section_kind"] == "upcoming" }
      expect(section).to be_present
      ids = section["content"].map { |item| item["id"] }
      expect(ids).to include(marked.id)
      expect(ids).not_to include(unmarked.id)
      expect(section["content"].first["content_badge"]["key"]).to eq("upcoming")
    end
  end

  describe "GET /search.json" do
    it "includes the resolved content badge" do
      content = create(:content, title: "The Matrix", content_type: "MOVIE", available: true)
      create(:content_badge, content: content, label: "Estreno", badge_type: "availability")

      get "/search.json", params: { query: "Matrix" }, headers: { "HTTP_USER_AGENT" => "RSpec" }

      expect(response).to have_http_status(:success)
      item = JSON.parse(response.body)["data"].find { |i| i["id"] == content.id }
      expect(item["content_badge"]["label"]).to eq("Estreno")
      expect(item["content_badge"]["source"]).to eq("manual")
    end
  end

  describe "GET /contents/:id.json" do
    it "exposes the resolved content badge" do
      content = create(:content, title: "Badge detail", available: true)

      get "/contents/#{content.id}.json", headers: { "HTTP_USER_AGENT" => "RSpec" }

      expect(response).to have_http_status(:success)
      badge = JSON.parse(response.body)["content_badge"]
      expect(badge).to have_key("label")
    end
  end
end
