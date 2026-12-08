# frozen_string_literal: true

class CreateProfileTasteProfiles < ActiveRecord::Migration[7.2]
  def change
    create_table :profile_taste_profiles, id: :uuid do |t|
      t.references :profile, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.jsonb :data, default: {}, null: false
      t.datetime :recalculated_at

      t.timestamps
    end
  end
end
