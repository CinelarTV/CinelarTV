# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin people management", type: :request do
  let(:admin_user) { create(:user) }
  let(:content) { create(:content, title: "Cast test content") }

  before do
    admin_user.add_role(:admin)
    sign_in admin_user
  end

  it "serves the SPA shell on a direct HTML visit (no .json suffix)" do
    profile = admin_user.profiles.first || create(:profile, user: admin_user)
    post "/session/select-profile", params: { profile_id: profile.id }

    get "/admin/content-manager/people", headers: { "Accept" => "text/html" }

    expect(response).to have_http_status(:success)
    expect(response.content_type).to include("text/html")
  end

  it "creates a manual person without tmdb id" do
    expect do
      post "/admin/content-manager/people", params: {
        person: { name: "Manual Actor", known_for_department: "Acting", biography: "Bio", place_of_birth: "Madrid" }
      }, as: :json
    end.to change(Person, :count).by(1)

    expect(response).to have_http_status(:created)
    json = JSON.parse(response.body)
    expect(json.dig("data", "name")).to eq("Manual Actor")
    expect(json.dig("data", "tmdb_id")).to be_nil
    expect(json.dig("data", "avatar_url")).to be_nil
  end

  it "searches people by name" do
    Person.create!(name: "Ada Lovelace")
    Person.create!(name: "Grace Hopper")

    get "/admin/content-manager/people", params: { q: "ada" }, as: :json

    expect(response).to have_http_status(:success)
    names = JSON.parse(response.body)["data"].map { |p| p["name"] }
    expect(names).to eq(["Ada Lovelace"])
  end

  it "updates a person" do
    person = Person.create!(name: "Old Name")

    put "/admin/content-manager/people/#{person.id}", params: { person: { name: "New Name", biography: "Updated" } }, as: :json

    expect(response).to have_http_status(:success)
    expect(person.reload.name).to eq("New Name")
    expect(person.biography).to eq("Updated")
  end

  it "builds a TMDB avatar URL when there is no local avatar" do
    person = Person.create!(name: "Tmdb Actor", tmdb_id: 42, profile_path: "/abc.jpg")

    expect(person.avatar_url).to eq("https://image.tmdb.org/t/p/w342/abc.jpg")
  end

  it "adds an existing person to cast and locks cast metadata" do
    person = Person.create!(name: "Existing Actor")

    expect do
      post "/admin/content-manager/#{content.id}/cast-members.json", params: {
        person_id: person.id, character_name: "Hero", order: 1
      }, as: :json
    end.to change(CastMember, :count).by(1)

    expect(response).to have_http_status(:created)
    expect(content.reload.metadata_locked?(:cast)).to be(true)
  end

  it "adds a new manual person to cast" do
    expect do
      post "/admin/content-manager/#{content.id}/cast-members.json", params: {
        person: { name: "Brand New Actor" }, character_name: "Villain"
      }, as: :json
    end.to change(Person, :count).by(1).and change(CastMember, :count).by(1)

    expect(response).to have_http_status(:created)
    json = JSON.parse(response.body)
    expect(json.dig("cast_member", "name")).to eq("Brand New Actor")
    expect(json.dig("cast_member", "character_name")).to eq("Villain")
  end

  it "merges a duplicate person into the target, moving cast memberships" do
    source = Person.create!(name: "Duplicate Actor", biography: "Source bio")
    target = Person.create!(name: "Canonical Actor")
    other_content = create(:content, title: "Second content")
    CastMember.create!(content: content, person: source, character_name: "Lead")
    CastMember.create!(content: content, person: target, character_name: "Lead")
    CastMember.create!(content: other_content, person: source, character_name: "Support")

    post "/admin/content-manager/people/#{source.id}/merge", params: { target_id: target.id }, as: :json

    expect(response).to have_http_status(:success)
    expect(Person.exists?(source.id)).to be(false)
    expect(CastMember.where(person_id: target.id).count).to eq(2)
    expect(target.reload.biography).to eq("Source bio")
  end

  it "queues a TMDB avatar download" do
    person = Person.create!(name: "Photo Actor", tmdb_id: 55, profile_path: "/photo.jpg")
    fetcher = instance_double(TmdbAvatarFetcher)
    allow(TmdbAvatarFetcher).to receive(:new).with(person).and_return(fetcher)
    allow(fetcher).to receive(:call).with(force: true).and_return(true)

    post "/admin/content-manager/people/#{person.id}/sync-avatar", as: :json

    expect(response).to have_http_status(:accepted)
    expect(fetcher).to have_received(:call).with(force: true)
  end

  it "filters people without avatar" do
    with_photo = Person.create!(name: "With Photo", profile_path: "/a.jpg")
    without_photo = Person.create!(name: "Without Photo")

    get "/admin/content-manager/people", params: { avatar: "without" }, as: :json

    names = JSON.parse(response.body)["data"].map { |p| p["name"] }
    expect(names).to include(without_photo.name)
    expect(names).not_to include(with_photo.name)
  end

  it "records an exclusion when removing a TMDB cast member" do
    person = Person.create!(name: "Tmdb Actor", tmdb_id: 777)
    cast_member = CastMember.create!(content: content, person: person, character_name: "X")

    expect do
      delete "/admin/content-manager/#{content.id}/cast-members/#{cast_member.id}.json", as: :json
    end.to change(CastMemberExclusion, :count).by(1)

    expect(response).to have_http_status(:success)
    expect(CastMemberExclusion.last.tmdb_person_id).to eq(777)
  end
end
