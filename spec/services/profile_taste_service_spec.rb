# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProfileTasteService do
  let(:profile) { create(:profile, name: "Taste profile") }
  let(:category) { Category.create!(name: "Drama", description: "Dramatic stories") }

  def create_event!(type, content: nil, properties: {}, occurred_at: Time.current)
    ProfileEvent.create!(profile: profile, content: content, event_type: type,
                         occurred_at: occurred_at, properties: properties,
                         client_event_id: SecureRandom.uuid)
  end

  it "turns watch sessions into category affinities" do
    watched = create(:content, title: "Watched drama")
    ContentCategory.create!(content: watched, category: category)
    create(:watch_session, profile: profile, content: watched,
                           duration_watched: 1800, total_duration: 1800, completed: true)

    taste = described_class.new(profile).compute

    expect(taste.dig("categories", category.id.to_s)).to be > 0
    expect(taste.dig("signals", watched.id.to_s)).to be > 0
    expect(taste["based_on"]).to eq("watch")
    expect(taste["source_title"]).to eq("Watched drama")
  end

  it "subtracts negative feedback from a title's score" do
    disliked = create(:content, title: "Not for me")
    create(:dislike, profile: profile, content: disliked)
    create_event!(:hide, content: disliked)

    taste = described_class.new(profile).compute

    expect(taste.dig("signals", disliked.id.to_s)).to be_nil
    expect(taste.dig("negative", disliked.id.to_s)).to be > 0
  end

  it "records search intent and the context of playback" do
    create_event!(:search, properties: { query: "  SCI-FI  " })
    create_event!(:search_click, properties: { query: "sci-fi" })

    taste = described_class.new(profile).compute

    expect(taste["search_queries"]).to include("sci-fi")
    expect(taste["based_on"]).to eq("search")
  end

  it "removes the positive signal when a title is unliked" do
    liked = create(:content, title: "Liked then unliked")
    ContentCategory.create!(content: liked, category: category)
    create(:like, profile: profile, content: liked)
    create_event!("unlike", content: liked)

    taste = described_class.new(profile).compute

    expect(taste.dig("signals", liked.id.to_s)).to be_nil
    expect(taste["based_on"]).not_to eq("like")
  end

  it "weighs recent activity more heavily than old activity" do
    content = create(:content)
    create_event!(:rewatch, content: content, occurred_at: 2.days.ago)
    recent = described_class.new(profile).compute.dig("signals", content.id.to_s)

    old_event = profile.profile_events.last
    old_event.update!(occurred_at: 80.days.ago)
    old = described_class.new(profile).compute.dig("signals", content.id.to_s)

    expect(recent).to be > old
  end
end
