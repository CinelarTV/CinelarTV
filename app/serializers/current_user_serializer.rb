# frozen_string_literal: true

# app/serializers/current_user_serializer.rb
class CurrentUserSerializer < ApplicationSerializer
  include Rails.application.routes.url_helpers
  include ActionView::Helpers::AssetUrlHelper

  attributes :id,
             :email,
             :username,
             :customer_id,
             :created_at,
             :updated_at,
             :confirmed,
             :confirmation_deadline,
             :locale

  attribute :is_subscribed, if: :include_subscription?
  attribute :subscription, if: :include_subscription?
  attribute :profiles, if: :include_profiles?
  attribute :current_profile, if: :include_profiles?
  attribute :profile_last_activity_at, if: :include_profiles?
  attribute :admin

  def as_json(options = {})
    include_profiles = @options[:include_profiles]
    include_subscription = @options.fetch(:include_subscription, true)
    activity_key = @options[:profile_last_activity_at].respond_to?(:to_i) ? @options[:profile_last_activity_at].to_i : @options[:profile_last_activity_at]
    cache_key = "user_v1/#{object.cache_key_with_version}/profile/#{@options[:current_profile_id]}/a#{activity_key}/p#{include_profiles}/s#{include_subscription}"

    CinelarTV.cache.fetch(cache_key, expires_in: 1.hour) do
      super(options)
    end
  end

  def include_profiles?
    @options[:include_profiles]
  end

  def include_subscription?
    @options.fetch(:include_subscription, true)
  end

  def current_profile
    object.profiles.find_by(id: @options[:current_profile_id])
  end

  def profile_last_activity_at
    activity = @options[:profile_last_activity_at]
    activity.respond_to?(:iso8601) ? activity.iso8601 : activity
  end

  def admin
    object.is_admin?
  end

  def confirmed
    object.confirmed?
  end

  def confirmation_deadline
    object.confirmation_deadline&.iso8601
  end

  def is_subscribed
    !!object.is_subscribed?
  end

  def subscription
    object.subscriptions.order(updated_at: :desc).first
  end

  def profiles
    object.profiles.order(:created_at).as_json(include: :preferences)
  end
end
