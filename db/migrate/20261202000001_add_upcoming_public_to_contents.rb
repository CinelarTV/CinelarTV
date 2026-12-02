# frozen_string_literal: true

class AddUpcomingPublicToContents < ActiveRecord::Migration[7.2]
  def change
    add_column :contents, :upcoming_public, :boolean, default: false, null: false

    add_index :contents, :upcoming_public,
              where: "upcoming_public = true AND scheduled_launch_at IS NOT NULL",
              name: "index_contents_on_upcoming_public"
  end
end
