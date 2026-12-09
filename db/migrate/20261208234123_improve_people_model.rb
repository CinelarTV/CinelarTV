# frozen_string_literal: true

class ImprovePeopleModel < ActiveRecord::Migration[7.2]
  def change
    # Permite personas creadas manualmente (sin TMDB). El índice único de
    # Postgres admite múltiples NULL, así que no hay colisión entre manuales.
    change_column_null :people, :tmdb_id, true

    add_column :people, :biography, :text
    add_column :people, :birthday, :date
    add_column :people, :deathday, :date
    add_column :people, :place_of_birth, :string
    add_column :people, :gender, :integer
    add_column :people, :popularity, :float

    add_index :people, :name
  end
end
