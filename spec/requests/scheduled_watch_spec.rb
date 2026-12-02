# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Scheduled content playback", type: :request do
  let(:user) { create(:user, confirmed_at: Time.current) }
  let(:profile) { user.profiles.first || create(:profile, user: user) }

  before do
    allow(SiteSetting).to receive(:profile_selection_timeout_hours).and_return(12)
    sign_in user
    post "/session/select-profile", params: { profile_id: profile.id }
  end

  def add_source(content)
    create(:video_source,
           videoable: content,
           storage_location: "local",
           format: "mp4",
           quality: "360",
           url: "https://example.com/video.mp4",
           trailer: false)
  end

  it "does not expose sources for scheduled content, even when available is true" do
    content = create(:content, title: "Future movie", content_type: "MOVIE", available: true,
                               scheduled_launch_at: 2.days.from_now, upcoming_public: true)
    add_source(content)

    get "/watch/#{content.id}.json", headers: { "HTTP_USER_AGENT" => "RSpec" }

    expect(response).to have_http_status(:unprocessable_entity)
    body = JSON.parse(response.body)
    expect(body["error_type"]).to eq("content_not_available")
    expect(body).not_to have_key("sources")
  end

  it "does not expose sources for upcoming content hidden from users" do
    content = create(:content, title: "Hidden premiere", content_type: "MOVIE", available: false,
                               scheduled_launch_at: 2.days.from_now, upcoming_public: true)
    add_source(content)

    get "/watch/#{content.id}.json", headers: { "HTTP_USER_AGENT" => "RSpec" }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(JSON.parse(response.body)).not_to have_key("sources")
  end

  it "allows playback once the scheduled date has passed" do
    content = create(:content, title: "Released movie", content_type: "MOVIE", available: true,
                               scheduled_launch_at: 2.days.from_now)
    content.update_column(:scheduled_launch_at, 1.day.ago)
    add_source(content)

    get "/watch/#{content.id}.json", headers: { "HTTP_USER_AGENT" => "RSpec" }

    expect(response).to have_http_status(:success)
    expect(JSON.parse(response.body).dig("data", "sources")).to be_an(Array)
  end

  it "still allows playback when watch session enqueue fails" do
    content = create(:content, title: "Released movie", content_type: "MOVIE", available: true,
                               scheduled_launch_at: 2.days.from_now)
    content.update_column(:scheduled_launch_at, 1.day.ago)
    add_source(content)
    allow(CreateWatchSessionJob).to receive(:perform_async).and_raise(StandardError, "redis unavailable")

    get "/watch/#{content.id}.json", headers: { "HTTP_USER_AGENT" => "RSpec" }

    expect(response).to have_http_status(:success)
    expect(JSON.parse(response.body).dig("data", "sources")).to be_an(Array)
  end
end