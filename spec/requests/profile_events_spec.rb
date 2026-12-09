# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Profile event telemetry", type: :request do
  let(:user) { create(:user, confirmed_at: Time.current) }
  let(:profile) { user.profiles.first || create(:profile, user: user) }
  let(:content) { create(:content, title: "Telemetry title") }

  before do
    sign_in user
    post "/session/select-profile", params: { profile_id: profile.id }
  end

  it "accepts a batch of valid events for the selected profile" do
    allow(IngestProfileEventsJob).to receive(:perform_async)

    post "/events/batch.json", params: {
      events: [
        {
          event_type: "impression",
          client_event_id: "evt-1",
          content_id: content.id,
          occurred_at: Time.current.iso8601,
          properties: { section: "recommended", position: 3 }
        },
        {
          event_type: "search",
          client_event_id: "evt-2",
          occurred_at: Time.current.iso8601,
          properties: { query: "drama" }
        }
      ]
    }, as: :json

    expect(response).to have_http_status(:accepted)
    expect(IngestProfileEventsJob).to have_received(:perform_async).with(
      profile.id,
      array_including(
        hash_including("event_type" => "impression", "properties" => hash_including("section" => "recommended")),
        hash_including("event_type" => "search", "properties" => hash_including("query" => "drama"))
      )
    )
  end

  it "normalizes mobile telemetry event names and whitelisted properties" do
    allow(IngestProfileEventsJob).to receive(:perform_async)
    now = Time.current.iso8601

    post "/events/batch.json", params: {
      events: [
        { event_type: "play_start", client_event_id: "evt-play", content_id: content.id,
          occurred_at: now, properties: { source: "native", device_type: "mobile", position: 12 } },
        { event_type: "content_click", client_event_id: "evt-click", content_id: content.id, occurred_at: now },
        { event_type: "unlike", client_event_id: "evt-unlike", content_id: content.id, occurred_at: now }
      ]
    }, as: :json

    expect(response).to have_http_status(:accepted)
    expect(IngestProfileEventsJob).to have_received(:perform_async).with(
      profile.id,
      array_including(
        hash_including(
          "event_type" => "play_start",
          "properties" => hash_including("source" => "native", "position" => 12.0)
        ),
        hash_including("event_type" => "content_click"),
        hash_including("event_type" => "unlike")
      )
    )
  end

  it "drops events referencing content outside the catalog" do
    allow(IngestProfileEventsJob).to receive(:perform_async)

    post "/events/batch.json", params: {
      events: [
        { event_type: "impression", client_event_id: "evt-3", content_id: SecureRandom.uuid }
      ]
    }, as: :json

    expect(response).to have_http_status(:accepted)
    expect(IngestProfileEventsJob).not_to have_received(:perform_async)
  end

  it "accepts events with a Doorkeeper bearer token (bigscreen client)" do
    sign_out user
    token = Doorkeeper::AccessToken.create!(
      resource_owner_id: user.id,
      application_id: nil,
      token: SecureRandom.hex(32),
      refresh_token: SecureRandom.hex(32),
      expires_in: 2.hours,
      scopes: "",
      current_profile_id: profile.id,
      profile_last_activity_at: Time.current
    )
    allow(IngestProfileEventsJob).to receive(:perform_async)

    post "/events/batch.json",
         params: { events: [{ event_type: "impression", client_event_id: "evt-tv-1", content_id: content.id,
                              properties: { section: "home", position: 2 } }] },
         as: :json,
         headers: { "Authorization" => "Bearer #{token.token}" }

    expect(response).to have_http_status(:accepted)
    expect(IngestProfileEventsJob).to have_received(:perform_async).with(profile.id, anything)
  end

  it "requires an authenticated user" do
    sign_out user

    post "/events/batch.json", params: { events: [] }, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
