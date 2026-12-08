# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Watch history", type: :request do
  let(:user) { create(:user, confirmed_at: Time.current) }
  let(:profile) { user.profiles.first || create(:profile, user: user) }

  before do
    sign_in user
    post "/session/select-profile", params: { profile_id: profile.id }
  end

  it "returns playback history for the selected profile with pagination metadata" do
    watched = create(:content, title: "Watched title")
    create(:watch_session, profile: profile, content: watched, duration_watched: 900, total_duration: 1800)

    get "/history.json", params: { page: 1, per_page: 10 }

    expect(response).to have_http_status(:ok)
    body = JSON.parse(response.body)
    expect(body.dig("data", 0, "title")).to eq("Watched title")
    expect(body.dig("data", 0, "watch_percentage")).to eq(50.0)
    expect(body.dig("data", 0, "play_path")).to eq("/watch/#{watched.id}")
    expect(body.dig("meta", "total")).to eq(1)
    expect(body.dig("meta", "page")).to eq(1)
  end

  it "never includes another profile's playback sessions" do
    other_profile = create(:profile, user: user, name: "Other Profile")
    own_content = create(:content, title: "My history")
    other_content = create(:content, title: "Other profile history")
    create(:watch_session, profile: profile, content: own_content)
    create(:watch_session, profile: other_profile, content: other_content)

    get "/history.json"

    titles = JSON.parse(response.body).fetch("data").map { |item| item["title"] }
    expect(titles).to include("My history")
    expect(titles).not_to include("Other profile history")
  end

  it "hides a title's playback history for this profile without deleting analytics sessions" do
    content = create(:content, title: "Hidden title")
    sessions = create_list(:watch_session, 2, profile: profile, content: content)

    delete "/history/#{sessions.first.id}.json"

    expect(response).to have_http_status(:no_content)
    expect(WatchSession.where(id: sessions.map(&:id))).to all(be_hidden_from_history)

    get "/history.json"
    expect(JSON.parse(response.body).fetch("data")).to be_empty
  end

  it "does not allow hiding another profile's history" do
    other_profile = create(:profile, user: user, name: "Other Profile")
    other_session = create(:watch_session, profile: other_profile)

    delete "/history/#{other_session.id}.json"

    expect(response).to have_http_status(:not_found)
    expect(other_session.reload.hidden_from_history).to be(false)
  end
end
