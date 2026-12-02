require "rails_helper"

RSpec.describe VideoSource, type: :model do
  let(:content) { create(:content) }

  describe "validations" do
    it "is valid with required playback attributes" do
      source = build(:video_source, videoable: content)

      expect(source).to be_valid
    end

    it "requires url, quality and format when temp_path is blank" do
      source = build(:video_source,
                     videoable: content,
                     url: nil,
                     quality: nil,
                     format: nil,
                     temp_path: nil)

      expect(source).not_to be_valid
      expect(source.errors[:url]).to be_present
      expect(source.errors[:quality]).to be_present
      expect(source.errors[:format]).to be_present
    end

    it "allows missing url, quality and format when temp_path is present" do
      source = build(:video_source,
                     videoable: content,
                     url: nil,
                     quality: nil,
                     format: nil,
                     temp_path: "tmp/transcoding/input.mp4")

      expect(source).to be_valid
    end
  end

  describe "scopes" do
    it "splits trailer and primary sources" do
      trailer_source = create(:video_source, videoable: content, trailer: true)
      primary_source = create(:video_source, videoable: content, trailer: false)

      expect(VideoSource.trailers).to include(trailer_source)
      expect(VideoSource.trailers).not_to include(primary_source)

      expect(VideoSource.content_sources).to include(primary_source)
      expect(VideoSource.content_sources).not_to include(trailer_source)
    end
  end

  describe "callbacks" do
    it "resets integrity fields when url changes" do
      source = create(:video_source, videoable: content)
      source.update_columns(media_status: "broken", failure_count: 3)

      source.update!(url: "https://cdn.example.com/new-file.mp4")

      expect(source.media_status).to eq("verified")
      expect(source.failure_count).to eq(0)
    end
  end
end
