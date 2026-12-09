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

  it "builds a like-based row only from liked content when basis is like" do
    other_category = Category.create!(name: "Comedy", description: "Funny stories")
    liked_content = create(:content, title: "Liked drama")
    watched_content = create(:content, title: "Watched comedy")
    like_candidate = create(:content, title: "More drama")
    watch_candidate = create(:content, title: "More comedy")
    ContentCategory.create!(content: liked_content, category: category)
    ContentCategory.create!(content: like_candidate, category: category)
    ContentCategory.create!(content: watched_content, category: other_category)
    ContentCategory.create!(content: watch_candidate, category: other_category)
    create(:like, profile: profile, content: liked_content)
    create(:watch_session, profile: profile, content: watched_content, duration_watched: 900, total_duration: 1800)

    result = described_class.new(profile).call(limit: 10, basis: :like)

    expect(result[:based_on]).to eq("like")
    expect(result[:title]).to eq("Liked drama")
    expect(result[:items].map(&:id)).to include(like_candidate.id)
    expect(result[:items].map(&:id)).not_to include(watch_candidate.id)
  end

  it "builds a watch-based row from watch history when basis is watch" do
    other_category = Category.create!(name: "Comedy", description: "Funny stories")
    liked_content = create(:content, title: "Liked drama")
    watched_content = create(:content, title: "Watched comedy")
    like_candidate = create(:content, title: "More drama")
    watch_candidate = create(:content, title: "More comedy")
    ContentCategory.create!(content: liked_content, category: category)
    ContentCategory.create!(content: like_candidate, category: category)
    ContentCategory.create!(content: watched_content, category: other_category)
    ContentCategory.create!(content: watch_candidate, category: other_category)
    create(:like, profile: profile, content: liked_content)
    create(:watch_session, profile: profile, content: watched_content, duration_watched: 900, total_duration: 1800)

    result = described_class.new(profile).call(limit: 10, basis: :watch)

    expect(result[:based_on]).to eq("watch")
    expect(result[:title]).to eq("Watched comedy")
    expect(result[:items].map(&:id)).to include(watch_candidate.id)
    expect(result[:items].map(&:id)).not_to include(like_candidate.id)
  end

  it "returns an empty row without falling back to popular content when the basis has no signals" do
    watched_content = create(:content, title: "Watched drama")
    ContentCategory.create!(content: watched_content, category: category)
    create(:watch_session, profile: profile, content: watched_content, duration_watched: 900, total_duration: 1800)

    result = described_class.new(profile).call(limit: 10, basis: :like)

    expect(result[:based_on]).to eq("like")
    expect(result[:items]).to be_empty
  end

  it "excludes ids provided by the caller" do
    liked_content = create(:content, title: "Favorite drama")
    candidate = create(:content, title: "Another drama")
    ContentCategory.create!(content: liked_content, category: category)
    ContentCategory.create!(content: candidate, category: category)
    create(:like, profile: profile, content: liked_content)

    result = described_class.new(profile).call(limit: 10, basis: :like, exclude_ids: [candidate.id])

    expect(result[:items].map(&:id)).not_to include(candidate.id)
  end

  it "ignores completed sessions with very little actual viewing" do
    barely_watched = create(:content, title: "Barely watched", content_type: "TVSHOW")
    ContentCategory.create!(content: barely_watched, category: category)
    create(:watch_session, profile: profile, content: barely_watched,
                           duration_watched: 200, total_duration: 1000, completed: true)

    result = described_class.new(profile).call(limit: 10, basis: :watch)

    expect(result[:items]).to be_empty
    expect(result[:title]).to be_nil
  end

  it "penalizes recommendations of a different content type" do
    series_seed = create(:content, title: "Liked series", content_type: "TVSHOW")
    series_candidate = create(:content, title: "Other series", content_type: "TVSHOW")
    movie_candidate = create(:content, title: "Popular movie", content_type: "MOVIE")
    [series_seed, series_candidate, movie_candidate].each do |content|
      ContentCategory.create!(content: content, category: category)
    end
    create(:like, profile: profile, content: series_seed)

    result = described_class.new(profile).call(limit: 10, basis: :like)

    expect(result[:items].map(&:id)).to include(series_candidate.id)
    expect(result[:items].first.id).to eq(series_candidate.id)
  end

  it "drops cross-type candidates whose shared category is only a minor tag" do
    extras = (1..4).map { |i| Category.create!(name: "Extra #{i}", description: "Extra") }
    seed = create(:content, title: "Cuento de una noche", content_type: "TVSHOW")
    movie = create(:content, title: "Popular animated movie", content_type: "MOVIE")
    series = create(:content, title: "Turkish drama series", content_type: "TVSHOW")
    ContentCategory.create!(content: seed, category: category)
    ([category] + extras).each { |cat| ContentCategory.create!(content: movie, category: cat) }
    ContentCategory.create!(content: series, category: category)
    ContentCategory.create!(content: series, category: extras.first)
    create(:watch_session, profile: profile, content: seed, duration_watched: 1800, total_duration: 1800,
                           completed: true)

    result = described_class.new(profile).call(limit: 10, basis: :watch)

    expect(result[:items].map(&:id)).to include(series.id)
    expect(result[:items].map(&:id)).not_to include(movie.id)
  end

  it "excludes disliked content from watch-based rows" do
    watched = create(:content, title: "Watched drama")
    candidate = create(:content, title: "Drama candidate")
    disliked = create(:content, title: "Disliked drama")
    [watched, candidate, disliked].each do |content|
      ContentCategory.create!(content: content, category: category)
    end
    create(:watch_session, profile: profile, content: watched, duration_watched: 900, total_duration: 1800)
    create(:dislike, profile: profile, content: disliked)

    result = described_class.new(profile).call(limit: 10, basis: :watch)

    expect(result[:items].map(&:id)).not_to include(disliked.id)
  end

  it "weights top-billed cast above secondary cast" do
    top_actor = Person.create!(name: "Top Actor")
    secondary_actor = Person.create!(name: "Secondary Actor")
    seed = create(:content, title: "Seed drama")
    top_candidate = create(:content, title: "Top actor drama")
    secondary_candidate = create(:content, title: "Secondary actor drama")
    [seed, top_candidate, secondary_candidate].each do |content|
      ContentCategory.create!(content: content, category: category)
    end
    CastMember.create!(content: seed, person: top_actor, order: 0)
    CastMember.create!(content: seed, person: secondary_actor, order: 10)
    CastMember.create!(content: top_candidate, person: top_actor, order: 0)
    CastMember.create!(content: secondary_candidate, person: secondary_actor, order: 10)
    create(:like, profile: profile, content: seed)

    result = described_class.new(profile).call(limit: 10, basis: :like)

    ids = result[:items].map(&:id)
    expect(ids).to include(top_candidate.id, secondary_candidate.id)
    expect(ids.index(top_candidate.id)).to be < ids.index(secondary_candidate.id)
  end

  it "ranks content sharing the seed's categories first in similar items" do
    seed = create(:content, title: "Seed title", content_type: "MOVIE")
    same_category = create(:content, title: "Same drama", content_type: "MOVIE")
    other_category = Category.create!(name: "ComedyOnly", description: "Comedy")
    [seed, same_category].each { |c| ContentCategory.create!(content: c, category: category) }
    12.times do |i|
      other = create(:content, title: "Other drama #{i}", content_type: "MOVIE")
      ContentCategory.create!(content: other, category: category)
    end
    different = create(:content, title: "Different comedy", content_type: "MOVIE")
    ContentCategory.create!(content: different, category: other_category)

    similar = seed.similar_items(n_results: 10)

    expect(similar.map(&:id)).to include(same_category.id)
    expect(similar.map(&:id)).not_to include(different.id)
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
