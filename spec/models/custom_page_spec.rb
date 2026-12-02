require "rails_helper"

RSpec.describe CustomPage, type: :model do
  it "persists JSON metadata" do
    page = create(:custom_page, metadata: { "layout" => "hero", "published" => true })

    expect(page.reload.metadata).to include("layout" => "hero", "published" => true)
  end

  it "enforces unique slug at database level" do
    create(:custom_page, slug: "about-us")

    expect { create(:custom_page, slug: "about-us") }.to raise_error(ActiveRecord::RecordNotUnique)
  end
end
