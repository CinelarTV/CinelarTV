# frozen_string_literal: true

class LocalesController < ApplicationController
  def index
    render json: {
      locales: Locale.selectable.map { |locale| { code: locale.code, name: locale.name } },
      default_locale: SiteSetting.default_locale
    }
  end
end
