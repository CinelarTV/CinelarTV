# frozen_string_literal: true

require "rails_helper"

RSpec.describe TmdbMetadataSyncService do
  let(:drama) { Category.create!(name: "Drama", description: "Dramas", tmdb_id: 18) }
  let(:comedy) { Category.create!(name: "Comedia", description: "Comedias", tmdb_id: 35) }
  let(:content) { create(:content, title: "Sync test", content_type: "MOVIE", tmdb_id: 123, year: nil) }

  def stub_tmdb(detail:, cast: [])
    allow(Tmdb::Movie).to receive(:detail).with(123).and_return(detail)
    allow(Tmdb::Movie).to receive(:cast).with(123).and_return(cast)
    allow(Tmdb::TV).to receive(:detail).and_return(detail)
    allow(Tmdb::TV).to receive(:cast).and_return(cast)
  end

  def person_data(id:, name:, order: 0)
    double("tmdb_person", id: id, name: name, character: "Char", order: order,
                          profile_path: "/p#{id}.jpg", known_for_department: "Acting")
  end

  it "fills missing year, language, country and adds categories/cast without deleting manual data" do
    drama
    comedy
    metadata_category = Category.create!(name: "Manual", description: "Manual", tmdb_id: 999)
    ContentCategory.create!(content: content, category: metadata_category)
    stub_tmdb(
      detail: {
        "release_date" => "2021-05-01", "original_language" => "tr",
        "production_countries" => [{ "iso_3166_1" => "TR" }],
        "genres" => [{ "id" => 18 }, { "id" => 35 }]
      },
      cast: [person_data(id: 7, name: "Actor One")]
    )

    result = described_class.new.call(content)

    expect(result.error).to be_nil
    expect(content.reload.year).to eq(2021)
    expect(content.original_language).to eq("tr")
    expect(content.origin_country).to eq("TR")
    expect(content.category_ids).to include(drama.id, comedy.id, metadata_category.id)
    expect(content.cast_members.count).to eq(1)
    expect(content.metadata_synced_at).to be_present
  end

  it "does not overwrite locked fields" do
    content.lock_metadata!(:year)
    content.update!(year: 1999)
    stub_tmdb(
      detail: {
        "release_date" => "2021-05-01", "original_language" => "en",
        "production_countries" => [{ "iso_3166_1" => "US" }],
        "genres" => [{ "id" => 18 }]
      }
    )

    result = described_class.new.call(content)

    expect(content.reload.year).to eq(1999)
    expect(result.locked_fields).to include("year")
  end

  it "expands TV-only genres to canonical local categories" do
    action = Category.create!(name: "Acción", description: "Acción", tmdb_id: 28)
    adventure = Category.create!(name: "Aventura", description: "Aventura", tmdb_id: 12)
    tv_action = Category.create!(name: "Action & Adventure", description: "TV", tmdb_id: 10_759)
    series = create(:content, title: "Series sync", content_type: "TVSHOW", tmdb_id: 456, year: nil)
    allow(Tmdb::TV).to receive(:detail).with(456).and_return(
      "first_air_date" => "2020-01-01", "original_language" => "ko",
      "origin_country" => ["KR"], "genres" => [{ "id" => 10_759 }]
    )
    allow(Tmdb::TV).to receive(:cast).with(456).and_return([])

    result = described_class.new.call(series)

    expect(series.reload.origin_country).to eq("KR")
    expect(series.category_ids).to include(action.id, adventure.id)
    expect(series.category_ids).not_to include(tv_action.id)
  end

  it "does not re-add excluded cast members" do
    CastMemberExclusion.create!(content: content, tmdb_person_id: 7)
    stub_tmdb(detail: { "genres" => [] },
              cast: [person_data(id: 7, name: "Excluded"), person_data(id: 8, name: "Kept")])

    result = described_class.new.call(content)

    expect(result.cast_skipped_excluded).to eq(1)
    expect(result.cast_added).to eq(1)
    expect(content.cast_members.map { |cm| cm.person.name }).to eq(["Kept"])
  end

  it "skips content flagged as manual_metadata" do
    content.update!(manual_metadata: true)

    result = described_class.new.call(content)

    expect(result.skipped_reason).to eq("manual_metadata")
  end

  it "reports possible duplicates against manual people without tmdb ids" do
    manual = Person.create!(name: "Actor One")
    CastMember.create!(content: content, person: manual)
    stub_tmdb(detail: { "genres" => [] }, cast: [person_data(id: 7, name: "actor one")])

    result = described_class.new.call(content)

    expect(result.possible_duplicate_people).to include("actor one")
  end
end
