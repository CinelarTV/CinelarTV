# frozen_string_literal: true

require "rails_helper"

RSpec.describe ContentBadge do
  describe "validations" do
    it "requires a label" do
      badge = build(:content_badge, label: nil)
      expect(badge).not_to be_valid
    end

    it "restricts badge_type to known values" do
      expect(build(:content_badge, badge_type: "trending")).not_to be_valid
      expect(build(:content_badge, badge_type: "prestige")).to be_valid
    end
  end

  describe "scopes" do
    it ".active excludes inactive badges" do
      create(:content_badge, active: false)
      expect(described_class.active).to be_empty
    end

    it ".active excludes expired badges" do
      create(:content_badge, active: true, expires_at: 1.day.ago)
      expect(described_class.active).to be_empty
    end

    it ".ordered orders by position" do
      content = create(:content)
      create(:content_badge, content: content, label: "B", position: 1)
      create(:content_badge, content: content, label: "A", position: 0)
      expect(described_class.ordered.pluck(:label)).to eq(%w[A B])
    end
  end

  describe "cache invalidation" do
    it "clears the badge cache when a badge changes" do
      allow(ContentBadgeService).to receive(:invalidate!)
      badge = create(:content_badge)
      badge.update!(label: "Renovado")
      expect(ContentBadgeService).to have_received(:invalidate!).at_least(:once)
    end
  end
end
