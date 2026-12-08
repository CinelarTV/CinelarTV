# frozen_string_literal: true

class AddHiddenFromHistoryToWatchSessions < ActiveRecord::Migration[7.2]
  def change
    add_column :watch_sessions, :hidden_from_history, :boolean, default: false, null: false
    add_index :watch_sessions, %i[profile_id hidden_from_history started_at],
              name: "index_watch_sessions_history_profile_started"
  end
end
