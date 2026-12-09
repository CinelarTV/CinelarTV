# frozen_string_literal: true

class AddMetadataSyncFieldsToContents < ActiveRecord::Migration[7.2]
  def change
    add_column :contents, :original_language, :string
    add_column :contents, :origin_country, :string
    add_column :contents, :metadata_synced_at, :datetime
    add_column :contents, :manual_metadata, :boolean, default: false, null: false
    add_column :contents, :metadata_overrides, :jsonb, default: {}, null: false

    add_index :contents, :original_language
    add_index :contents, :origin_country

    create_table :cast_member_exclusions, id: :uuid do |t|
      t.references :content, type: :uuid, foreign_key: true, null: false
      t.integer :tmdb_person_id, null: false
      t.timestamps
    end
    add_index :cast_member_exclusions, %i[content_id tmdb_person_id],
              unique: true, name: "index_cast_member_exclusions_on_content_and_person"
  end
end
