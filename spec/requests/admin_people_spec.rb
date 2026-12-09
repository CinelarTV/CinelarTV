# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin people management", type: :request do
  let(:admin_user) { create(:user) }
  let(:content) { create(:content, title: "Cast test content") }

  before do
    admin_user.add_role(:admin)
    sign_in admin_user
  end

  it "creates a manual person without tmdb id" do
    expect do
      post "/admin/people.json", params: {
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

    get "/admin/people.json", params: { q: "ada" }, as: :json

    expect(response).to have_http_status(:success)
    names = JSON.parse(response.body)["data"].map { |p| p["name"] }
    expect(names).to eq(["Ada Lovelace"])
  end

  it "updates a person" do
    person = Person.create!(name: "Old Name")

    put "/admin/people/#{person.id}.json", params: { person: { name: "New Name", biography: "Updated" } }, as: :json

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
