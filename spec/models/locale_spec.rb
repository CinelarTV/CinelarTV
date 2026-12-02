# frozen_string_literal: true

require "rails_helper"

RSpec.describe Locale do
  describe ".normalize" do
    it "accepts underscores and mixed case" do
      expect(described_class.normalize("es_MX")).to eq("es-MX")
      expect(described_class.normalized_code("ES-mx")).to eq("es-MX")
    end

    it "returns nil for blank input" do
      expect(described_class.normalize(" ")).to be_nil
    end
  end

  describe ".enabled_codes" do
    it "contains the seeded enabled locales" do
      expect(described_class.enabled_codes).to include("en", "es", "es-MX", "pt", "pt-BR")
      expect(described_class.enabled_codes).not_to include("de-DE")
    end
  end

  describe ".metadata_language_for" do
    it "keeps the regional tag for text" do
      expect(described_class.metadata_language_for("es-MX")).to eq("es-MX")
    end

    it "uses TMDB's no-language code for neutral artwork" do
      expect(described_class.metadata_language_for("no_lang")).to eq("xx")
    end
  end

  describe ".image_language_for" do
    it "maps regional locales to ISO 639-1" do
      expect(described_class.image_language_for("es-MX")).to eq("es")
      expect(described_class.image_language_for("pt-BR")).to eq("pt")
    end

    it "uses no_lang for neutral artwork" do
      expect(described_class.image_language_for("no_lang")).to eq("no_lang")
    end
  end

  describe ".image_fallback_chain" do
    it "falls back from the region to the base language, site default, English and neutral" do
      allow(SiteSetting).to receive(:default_locale).and_return("es")

      expect(described_class.image_fallback_chain("es-MX")).to eq(%w[es en no_lang])
    end
  end

  describe ".translate" do
    it "walks the regional fallback chain before English" do
      translations = { "es" => "Hola", "en" => "Hello" }
      expect(described_class.translate(translations, "es-MX", "fallback")).to eq("Hola")
      expect(described_class.translate(translations, "de-DE", "fallback")).to eq("Hello")
      expect(described_class.translate({}, "de-DE", "fallback")).to eq("fallback")
    end
  end
end
