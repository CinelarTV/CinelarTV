# frozen_string_literal: true

require "rails_helper"

RSpec.describe TmdbBackdropFetcher do
  let(:content) { create(:content, tmdb_id: 550, content_type: "MOVIE") }

  before do
    allow(SiteSetting).to receive(:tmdb_api_key).and_return("api-key")
  end

  def stub_images(backdrops)
    response = instance_double(HTTParty::Response, parsed_response: { "backdrops" => backdrops })
    allow(HTTParty).to receive(:get).and_return(response)
  end

  it "requests only the ISO-639-1 image language and picks the most voted match" do
    backdrops = [
      { "iso_639_1" => nil, "file_path" => "/neutral.jpg", "vote_count" => 50 },
      { "iso_639_1" => "es", "file_path" => "/first.jpg", "vote_count" => 2 },
      { "iso_639_1" => "es", "file_path" => "/best.jpg", "vote_count" => 9 }
    ]
    stub_images(backdrops)

    fetcher = described_class.new(content, locale: "es-MX")
    allow(fetcher).to receive(:download_backdrop).and_return("/tmp/backdrop.jpg")
    expect(ImageProcessingJob).to receive(:perform_async)
      .with("Content", content.id, "backdrop", "/tmp/backdrop.jpg", "es")

    fetcher.call

    expect(HTTParty).to have_received(:get).with(
      "https://api.themoviedb.org/3/movie/550/images?api_key=api-key&include_image_language=es"
    )
  end

  it "does not enqueue anything when the locale has no backdrop" do
    stub_images([{ "iso_639_1" => nil, "file_path" => "/neutral.jpg", "vote_count" => 50 }])

    expect(ImageProcessingJob).not_to receive(:perform_async)
    described_class.new(content, locale: "es-MX").call
  end

  it "selects language-neutral artwork for no_lang" do
    backdrops = [
      { "iso_639_1" => "en", "file_path" => "/english.jpg", "vote_count" => 2 },
      { "iso_639_1" => nil, "file_path" => "/neutral.jpg", "vote_count" => 5 }
    ]
    stub_images(backdrops)

    fetcher = described_class.new(content, locale: "no_lang")
    allow(fetcher).to receive(:download_backdrop).and_return("/tmp/backdrop.jpg")
    expect(ImageProcessingJob).to receive(:perform_async)
      .with("Content", content.id, "backdrop", "/tmp/backdrop.jpg", "no_lang")

    fetcher.call
  end
end
