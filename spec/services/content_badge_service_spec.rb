# frozen_string_literal: true

require "rails_helper"

RSpec.describe ContentBadgeService do
  before do
    Rails.cache.clear
    allow(SiteSetting).to receive(:enable_auto_content_badges).and_return(true)
    allow(SiteSetting).to receive(:badge_best_rated_min_votes).and_return(5)
    allow(SiteSetting).to receive(:badge_best_rated_min_ratio).and_return(80)
    allow(SiteSetting).to receive(:badge_trending_days).and_return(7)
    allow(SiteSetting).to receive(:badge_trending_min_plays).and_return(5)
    allow(SiteSetting).to receive(:badge_most_viewed_min_views).and_return(20)
    allow(SiteSetting).to receive(:badge_new_days).and_return(14)
    allow(SiteSetting).to receive(:badge_priority).and_return("manual,upcoming,best_rated,trending,most_viewed,new")
  end

  after { Rails.cache.clear }

  def badge_for(content)
    described_class.badge_map(content_ids: [content.id])[content.id.to_s]
  end

  describe ".badge_map" do
    it "returns an empty hash for an empty catalog" do
      expect(described_class.badge_map).to eq({})
    end

    it "caches the resolved map" do
      cache = ActiveSupport::Cache::MemoryStore.new
      allow(Rails).to receive(:cache).and_return(cache)
      content = create(:content, title: "Cached", content_type: "MOVIE")

      described_class.badge_map

      expect(cache.read(ContentBadgeService::CACHE_KEY)).to be_present
      expect(content.reload).to be_present
    end

    it "invalidates the cache" do
      cache = ActiveSupport::Cache::MemoryStore.new
      allow(Rails).to receive(:cache).and_return(cache)
      create(:content, title: "Invalidated", content_type: "MOVIE")

      described_class.badge_map
      expect { described_class.invalidate! }
        .to change { cache.read(ContentBadgeService::CACHE_KEY) }.to(nil)
    end
  end

  describe "automatic badges" do
    it "badges content explicitly marked as upcoming" do
      content = create(:content, title: "Coming soon", available: false,
                                 scheduled_launch_at: 2.days.from_now, upcoming_public: true)

      badge = badge_for(content)

      expect(badge[:key]).to eq("upcoming")
      expect(badge[:label]).to eq(I18n.t("js.badges.upcoming"))
      expect(badge[:badge_type]).to eq("availability")
    end

    it "ignores scheduled content that was not marked as upcoming" do
      content = create(:content, title: "Hidden premiere", available: false,
                                 scheduled_launch_at: 2.days.from_now)

      expect(badge_for(content)).to be_nil
    end

    it "prefers upcoming over metric badges" do
      content = create(:content, title: "Upcoming popular", available: false,
                                 scheduled_launch_at: 2.days.from_now, upcoming_public: true)
      create(:content_analytic, content: content, total_views: 100)

      expect(badge_for(content)[:key]).to eq("upcoming")
    end

    it "badges recent content as new" do
      content = create(:content, title: "Fresh movie", content_type: "MOVIE")

      badge = badge_for(content)

      expect(badge[:key]).to eq("new_movie")
      expect(badge[:source]).to eq("automatic")
      expect(badge[:label]).to eq(I18n.t("js.badges.new_movie"))
    end

    it "uses the tvshow label for series" do
      content = create(:content, title: "Fresh series", content_type: "TVSHOW")

      expect(badge_for(content)[:key]).to eq("new_tvshow")
    end

    it "badges content with enough recent reproductions as trending" do
      content = create(:content, title: "Trending movie", content_type: "MOVIE", created_at: 1.month.ago)
      profile = create(:profile, name: "User one")
      5.times { create(:reproduction, content: content, profile: profile, played_at: 1.day.ago) }

      expect(badge_for(content)[:key]).to eq("trending")
    end

    it "ignores reproductions outside the trending window" do
      content = create(:content, title: "Old plays", content_type: "MOVIE", created_at: 1.month.ago)
      profile = create(:profile, name: "User two")
      5.times { create(:reproduction, content: content, profile: profile, played_at: 30.days.ago) }

      expect(badge_for(content)&.dig(:key)).not_to eq("trending")
    end

    it "badges content with enough views as most viewed" do
      content = create(:content, title: "Popular", created_at: 1.month.ago)
      create(:content_analytic, content: content, total_views: 42)

      expect(badge_for(content)[:key]).to eq("most_viewed")
    end

    it "badges content with a high like ratio as best rated" do
      content = create(:content, title: "Loved", created_at: 1.month.ago)
      voters = Array.new(9) { |i| create(:profile, name: "Voter #{i}") }
      voters.each { |p| create(:like, content: content, profile: p) }
      create(:dislike, content: content, profile: create(:profile, name: "Voter two"))

      expect(badge_for(content)[:key]).to eq("best_rated")
    end

    it "requires a minimum amount of votes for best rated" do
      content = create(:content, title: "Few votes", created_at: 1.month.ago)
      create(:like, content: content, profile: create(:profile, name: "Voter one"))

      expect(badge_for(content)&.dig(:key)).not_to eq("best_rated")
    end

    it "requires the minimum ratio for best rated" do
      content = create(:content, title: "Mixed", created_at: 1.month.ago)
      5.times { |i| create(:like, content: content, profile: create(:profile, name: "Liker #{i}")) }
      5.times { |i| create(:dislike, content: content, profile: create(:profile, name: "Disliker #{i}")) }

      expect(badge_for(content)&.dig(:key)).not_to eq("best_rated")
    end

    it "does not badge unavailable content" do
      content = create(:content, title: "Hidden", available: false)

      expect(badge_for(content)).to be_nil
    end

    it "does nothing when automatic badges are disabled" do
      allow(SiteSetting).to receive(:enable_auto_content_badges).and_return(false)
      content = create(:content, title: "No auto badge")

      expect(badge_for(content)).to be_nil
    end
  end

  describe "priority" do
    it "prefers the manual badge over automatic ones" do
      content = create(:content, title: "Manual wins")
      create(:content_badge, content: content, label: "Estreno", badge_type: "availability")
      create(:content_analytic, content: content, total_views: 100)

      badge = badge_for(content)

      expect(badge[:source]).to eq("manual")
      expect(badge[:label]).to eq("Estreno")
    end

    it "respects a custom priority order" do
      allow(SiteSetting).to receive(:badge_priority).and_return("most_viewed,trending,new")
      content = create(:content, title: "Custom order", created_at: 1.month.ago)
      create(:content_analytic, content: content, total_views: 100)
      profile = create(:profile, name: "Voter three")
      5.times { create(:reproduction, content: content, profile: profile, played_at: 1.day.ago) }

      expect(badge_for(content)[:key]).to eq("most_viewed")
    end
  end
end
