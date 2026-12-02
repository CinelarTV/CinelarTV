# frozen_string_literal: true

require "rails_helper"

RSpec.describe "User locale", type: :request do
  let(:user) { create(:user) }

  before { sign_in user }

  it "updates the preferred locale" do
    put "/user/locale.json", params: { locale: "es_MX" }

    expect(response).to have_http_status(:ok)
    expect(user.reload.locale).to eq("es-MX")
    expect(I18n.locale).to eq(:"es-MX")
  end

  it "rejects locales that are not enabled" do
    put "/user/locale.json", params: { locale: "de-DE" }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(user.reload.locale).to be_nil
  end

  it "exposes enabled locales" do
    get "/locales.json"

    expect(response).to have_http_status(:ok)
    codes = JSON.parse(response.body).fetch("locales").map { |entry| entry["code"] }
    expect(codes).to include("en", "es", "es-MX", "pt-BR")
    expect(codes).not_to include("de-DE")
  end
end
