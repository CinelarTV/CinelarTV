# frozen_string_literal: true

class CreateProfileEvents < ActiveRecord::Migration[7.2]
  def change
    create_table :profile_events, id: :uuid do |t|
      t.references :profile, type: :uuid, null: false, foreign_key: true
      t.string :event_type, null: false
      t.references :content, type: :uuid, foreign_key: true
      t.references :episode, type: :uuid, foreign_key: true
      t.datetime :occurred_at, null: false
      t.jsonb :properties, default: {}, null: false
      t.string :client_event_id

      t.timestamps
    end

    add_index :profile_events, %i[profile_id occurred_at]
    add_index :profile_events, %i[profile_id event_type occurred_at]
    add_index :profile_events, :client_event_id,
              unique: true,
              where: "client_event_id IS NOT NULL",
              name: "index_profile_events_on_client_event_id"
  end
end
