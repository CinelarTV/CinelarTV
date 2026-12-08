# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProfileRecommendationService do
  let(:profile) { create(:profile, name: "Test Profile") }
  let(:category) { Category.create!(name: "Drama", description: "Dramatic stories") }

  it "recommends available content based on categories of liked content" do
    liked_content = create(:content, title: "Favorite drama")
    candidate = create(:content, title: "Another drama")
    ContentCategory.create!(content: liked_content, category: category)
    ContentCategory.create!(content: candidate, category: category)
    create(:like, profile: profile, content: liked_content)

    result = described_class.new(profile).call(limit: 10)

    expect(result[:based_on]).to eq("like")
    expect(result[:title]).to eq("Favorite drama")
    expect(result[:items].map(&:id)).to include(candidate.id)
    expect(result[:items].map(&:id)).not_to include(liked_content.id)
  end

  it "uses meaningful watch sessions as preference signals" do
    watched_content = create(:content, title: "Watched drama")
    candidate = create(:content, title: "Recommended drama")
    ContentCategory.create!(content: watched_content, category: category)
    ContentCategory.create!(content: candidate, category: category)
    create(:watch_session, profile: profile, content: watched_content, duration_watched: 900, total_duration: 1800)

    result = described_class.new(profile).call(limit: 10)

    expect(result[:based_on]).to eq("watch")
    expect(result[:title]).to eq("Watched drama")
    expect(result[:items].map(&:id)).to include(candidate.id)
    expect(result[:items].map(&:id)).not_to include(watched_content.id)
  end

  it "falls back to popular content when the profile has no signals" do
    popular = create(:content, title: "Popular title")
    create(:content_analytic, content: popular, total_views: 100)

    result = described_class.new(profile).call(limit: 10)

    expect(result[:based_on]).to eq("popular")
    expect(result[:items].map(&:id)).to include(popular.id)
  end

  it "does not recommend disliked or unavailable content" do
    disliked = create(:content, title: "Not for me")
    unavailable = create(:content, title: "Unreleased", available: false)
    liked = create(:content, title: "Favorite")
    category_candidates = create(:content, title: "Candidate")
    [disliked, unavailable, liked, category_candidates].each do |content|
      ContentCategory.create!(content: content, category: category)
    end
    create(:like, profile: profile, content: liked)
    create(:dislike, profile: profile, content: disliked)

    items = described_class.new(profile).call(limit: 10)[:items]

    expect(items.map(&:id)).not_to include(disliked.id, unavailable.id)
  end

  it "restricts recommendations to the requested content type" do
    liked_series = create(:content, title: "Liked series", content_type: "TVSHOW")
    movie_candidate = create(:content, title: "Movie candidate", content_type: "MOVIE")
    series_candidate = create(:content, title: "Series candidate", content_type: "TVSHOW")
    [liked_series, movie_candidate, series_candidate].each do |content|
      ContentCategory.create!(content: content, category: category)
    end
    create(:like, profile: profile, content: liked_series)

    result = described_class.new(profile).call(limit: 10, content_type: "MOVIE")

    expect(result[:items].map(&:content_type).uniq).to eq(["MOVIE"])
    expect(result[:items].map(&:id)).to include(movie_candidate.id)
    expect(result[:items].map(&:id)).not_to include(series_candidate.id)
  end
end
