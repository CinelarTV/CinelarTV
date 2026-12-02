# frozen_string_literal: true

require "rails_helper"

RSpec.describe Content, type: :model do
  describe "scheduled launch" do
    describe ".public_upcoming" do
      it "returns only content explicitly marked as upcoming" do
        marked = create(:content, title: "Marked", available: false,
                                  scheduled_launch_at: 2.days.from_now, upcoming_public: true)
        unmarked = create(:content, title: "Unmarked", available: false,
                                    scheduled_launch_at: 2.days.from_now)

        expect(described_class.public_upcoming).to contain_exactly(marked)
        expect(described_class.public_upcoming).not_to include(unmarked)
      end

      it "ignores past launch dates" do
        content = create(:content, title: "Past", available: false,
                                   scheduled_launch_at: 2.days.from_now, upcoming_public: true)
        content.update_column(:scheduled_launch_at, 1.day.ago)

        expect(described_class.public_upcoming).not_to include(content)
      end

      it "orders by launch date" do
        later = create(:content, title: "Later", available: false,
                                 scheduled_launch_at: 5.days.from_now, upcoming_public: true)
        sooner = create(:content, title: "Sooner", available: false,
                                  scheduled_launch_at: 1.day.from_now, upcoming_public: true)

        expect(described_class.public_upcoming.to_a).to eq([sooner, later])
      end
    end

    it "clears upcoming_public when the launch date is removed" do
      content = create(:content, title: "Cleared", available: false,
                                 scheduled_launch_at: 2.days.from_now, upcoming_public: true)

      content.update!(scheduled_launch_at: nil)

      expect(content.upcoming_public).to be(false)
    end

    describe ".publish_scheduled!" do
      it "publishes scheduled content regardless of the available flag" do
        hidden = create(:content, title: "Hidden flag", available: false,
                                  scheduled_launch_at: 2.days.from_now, upcoming_public: true)
        visible = create(:content, title: "Visible flag", available: true,
                                   scheduled_launch_at: 2.days.from_now, upcoming_public: true)
        ids = [hidden.id, visible.id]
        described_class.where(id: ids).update_all(scheduled_launch_at: 1.day.ago)

        described_class.publish_scheduled!

        reloaded = described_class.where(id: ids)
        expect(reloaded.pluck(:available)).to eq([true, true])
        expect(reloaded.pluck(:scheduled_launch_at)).to eq([nil, nil])
        expect(reloaded.pluck(:upcoming_public)).to eq([false, false])
      end

      it "does not touch future launches" do
        future = create(:content, title: "Future", available: false,
                                  scheduled_launch_at: 2.days.from_now, upcoming_public: true)

        described_class.publish_scheduled!

        expect(future.reload).to have_attributes(available: false, upcoming_public: true)
        expect(future.scheduled_launch_at).to be > Time.current
      end
    end
  end
end
