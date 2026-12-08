# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Catalog by type", type: :request do
  let(:user) { create(:user, confirmed_at: Time.current) }
  let(:profile) { user.profiles.first || create(:profile, user: user, name: "Main Profile") }

  before do
    allow(IpInfo).to receive(:lookup).and_return({})
  end

  def create_token(profile_id:)
    Doorkeeper::AccessToken.create!(
      resource_owner_id: user.id,
      application_id: nil,
      token: SecureRandom.hex(32),
      refresh_token: SecureRandom.hex(32),
      expires_in: 2.hours,
      scopes: "",
      current_profile_id: profile_id,
      profile_last_activity_at: Time.current
    )
  end

  it "returns only movies from /movies.json with watch paths" do
    movie = create(:content, title: "A movie", content_type: "MOVIE")
    create(:content, title: "A series", content_type: "TVSHOW")

    get "/movies.json"

    expect(response).to have_http_status(:ok)
    sections = JSON.parse(response.body).fetch("content")
    items = sections.flat_map { |section| section.fetch("content") }

    expect(items).not_to be_empty
    expect(items.map { |item| item["content_type"] }.uniq).to eq(["MOVIE"])
    expect(items.map { |item| item["id"] }).to include(movie.id)
    expect(items.map { |item| item["watch_path"] }.uniq).to eq(["/watch/#{movie.id}"])
  end

  it "returns only series from /series.json" do
    create(:content, title: "A movie", content_type: "MOVIE")
    series = create(:content, title: "A series", content_type: "TVSHOW")

    get "/series.json"

    expect(response).to have_http_status(:ok)
    items = JSON.parse(response.body).fetch("content").flat_map { |section| section.fetch("content") }

    expect(items).not_to be_empty
    expect(items.map { |item| item["content_type"] }.uniq).to eq(["TVSHOW"])
    expect(items.map { |item| item["id"] }).to include(series.id)
  end

  it "uses different ETags for movies and series" do
    get "/movies.json"
    movies_etag = response.headers["ETag"]

    get "/series.json"
    series_etag = response.headers["ETag"]

    expect(movies_etag).to be_present
    expect(series_etag).to be_present
    expect(movies_etag).not_to eq(series_etag)
  end

  it "honours the selected profile from a device token" do
    token = create_token(profile_id: profile.id)
    own_movie = create(:content, title: "Own movie", content_type: "MOVIE")
    ContinueWatching.create!(
      profile: profile,
      content: own_movie,
      progress: 30,
      duration: 100,
      last_watched_at: Time.current
    )

    get "/movies.json", headers: { "Authorization" => "Bearer #{token.token}" }

    expect(response).to have_http_status(:ok)
    items = JSON.parse(response.body).fetch("content").flat_map { |section| section.fetch("content") }
    expect(items.map { |item| item["id"] }).to include(own_movie.id)
  end
end
