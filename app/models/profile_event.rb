# frozen_string_literal: true

class ProfileEvent < ApplicationRecord
  EVENT_TYPES = %w[
    impression play_start pause resume seek rate_change complete abandon rewatch
    trailer_play search search_click content_click like unlike dislike hide content_view progress
  ].freeze

  belongs_to :profile
  belongs_to :content, optional: true
  belongs_to :episode, optional: true

  validates :event_type, presence: true, inclusion: { in: EVENT_TYPES }
  validates :occurred_at, presence: true
  validates :client_event_id, uniqueness: true, allow_nil: true

  scope :recent, ->(since = 90.days.ago) { where(occurred_at: since..) }
  scope :of_type, ->(*types) { where(event_type: types.flatten.map(&:to_s)) }
  scope :ordered, -> { order(:occurred_at) }
end
