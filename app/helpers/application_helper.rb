# frozen_string_literal: true

require "uri"

module ApplicationHelper
  def device
    agent = request.user_agent
    return "tablet" if agent =~ /(tablet|ipad)|(android(?!.*mobile))/i
    return "mobile" if agent =~ /Mobile/

    "desktop"
  end

  def preloaded_json
    user_data = build_user_data

    preloaded = {
      SiteSettings: SiteSetting.exposed_settings,
      Locales: Locale.selectable.map { |locale| { code: locale.code, name: locale.name } },
      isMobile: device == "mobile",
      currentUser: user_data,
      pendingReturnTo: session.delete(:pending_return_to),
    }

    preloaded[:homepageData] = homepage_data if request.path == "/"

    preloaded.to_json.html_safe
  end

  def inline_svg_sprite
    return unless SiteSetting.experimental_icon_engine

    begin
      SvgSprite.cached_bundle
    rescue => e
      Rails.logger.warn("[SvgSprite] Failed to generate sprite: #{e.message}")
      nil
    end
  end

  def plugin_bootstrap_script
    payload = {
      plugins: Plugin::ThirdPartyLoader.frontend_entries
    }
    content_tag(:script, "window.__CINELARTV_PLUGIN_BOOTSTRAP__=#{payload.to_json};".html_safe, nonce: true)
  end

  def include_splash?
    SiteSetting.enable_splash_screen
  end

  def render_external_scripts
    scripts = (SiteSetting.external_scripts || "").split("|")
    if SiteSetting.enable_chromecast
      scripts << "https://www.gstatic.com/cv/js/sender/v1/cast_sender.js?loadCastFramework=1"
    end
    scripts << "https://app.lemonsqueezy.com/js/lemon.js" if SiteSetting.enable_lemon_squeezy_provider

    scripts.map { |s| javascript_include_tag(s, defer: true) }.join.html_safe
  end

  def render_external_stylesheets
    (SiteSetting.external_stylesheets || "").split("|").map do |stylesheet|
      stylesheet_link_tag(stylesheet)
    end.join.html_safe
  end

  def render_custom_head_content
    return "" if SiteSetting.custom_head_content.blank?
    raw SiteSetting.custom_head_content
  end

  def render_custom_body_begin_content
    return "" if SiteSetting.custom_body_begin_content.blank?
    raw SiteSetting.custom_body_begin_content
  end

  def render_custom_body_end_content
    return "" if SiteSetting.custom_body_end_content.blank?
    raw SiteSetting.custom_body_end_content
  end

  def resolve_stream_url(url)
    return url if url.blank?
    return url unless SiteSetting.live_tv_proxy_mode.to_s == "internal"
    return url unless request.ssl?
    return url if https_url?(url)

    live_proxy_path(url: url)
  end

  def canonical_base
    (SiteSetting.base_url.presence || (request.protocol + request.host_with_port)).sub(%r{/\z}, "")
  end

  def canonical_url(path = nil)
    base = canonical_base
    path = request.path if path.nil?
    "#{base}#{path.start_with?('/') ? path : "/#{path}"}"
  end

  def seo_title
    if defined?(@title) && @title.present?
      "#{@title} | #{SiteSetting.site_name}"
    else
      SiteSetting.site_name
    end
  end

  def seo_description
    if defined?(@description) && @description.present?
      @description
    else
      SiteSetting.site_description.presence
    end
  end

  def seo_image
    if defined?(@banner) && @banner.present?
      @banner
    else
      SiteSetting.site_mobile_logo
    end
  end

  def og_type
    if defined?(@content) && @content.present?
      @content.content_type == "MOVIE" ? "video.movie" : "video.tv_show"
    else
      "website"
    end
  end

  private

  def https_url?(url)
    parsed = URI.parse(url)
    parsed.is_a?(URI::HTTPS)
  rescue URI::InvalidURIError
    false
  end

  def build_user_data
    return nil unless current_user

    is_admin_page = request.path.start_with?("/admin")
    profile_id = controller.respond_to?(:resolved_profile_id) ? controller.resolved_profile_id : nil
    activity_at = profile_id.present? && controller.respond_to?(:profile_activity_last_at) ? controller.profile_activity_last_at : nil

    CurrentUserSerializer.new(current_user, {
                                include_profiles: true,
                                include_subscription: !is_admin_page,
                                current_profile_id: profile_id,
                                profile_last_activity_at: activity_at
                              }).serializable_hash
  end
end
