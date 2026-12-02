# frozen_string_literal: true

require "rails_helper"

RSpec.describe Imageable do
  let(:content) { create(:content) }

  def add_backdrop(locale, url, variant: "original", format: "webp")
    content.image_variants.create!(
      image_type: "backdrop",
      variant: variant,
      format: format,
      locale: locale,
      url: url
    )
  end

  describe "#image_url_for" do
    it "returns the neutral artwork by default" do
      add_backdrop("no_lang", "/neutral.webp")
      expect(content.image_url_for("backdrop")).to eq("/neutral.webp")
    end

    it "follows the regional fallback chain" do
      add_backdrop("no_lang", "/neutral.webp")
      add_backdrop("es", "/spanish.webp")
      add_backdrop("pt", "/portuguese.webp")

      expect(content.image_url_for("backdrop", locale: "es-MX")).to eq("/spanish.webp")
      expect(content.image_url_for("backdrop", locale: "pt-BR")).to eq("/portuguese.webp")
    end
  end

  describe "#image_variants_for" do
    it "returns only the first matching locale in the chain" do
      add_backdrop("no_lang", "/neutral.webp")
      add_backdrop("es", "/spanish.webp", variant: "medium")
      add_backdrop("es", "/spanish-small.webp", variant: "thumbnail")

      expect(content.image_variants_for("backdrop", locale: "es-MX").keys).to eq(%w[medium thumbnail])
    end

    it "supports exact locale lookups for the admin" do
      add_backdrop("no_lang", "/neutral.webp")
      add_backdrop("es", "/spanish.webp")

      expect(content.image_variants_for("backdrop", locale: "es", exact_locale: true).dig("original", "webp"))
        .to eq("/spanish.webp")
      expect(content.image_variants_for("backdrop", locale: "en", exact_locale: true)).to be_empty
    end
  end

  describe "#image_variant_locale_for" do
    it "returns the locale that matched through the fallback chain" do
      add_backdrop("no_lang", "/neutral.webp")
      add_backdrop("es", "/spanish.webp")

      expect(content.image_variant_locale_for("backdrop", locale: "es-MX")).to eq("es")
      expect(content.image_variant_locale_for("backdrop", locale: "de-DE")).to eq(Locale.image_language_for(SiteSetting.default_locale))
    end

    it "returns nil when no variants exist" do
      expect(content.image_variant_locale_for("backdrop", locale: "es-MX")).to be_nil
    end
  end
end
