# frozen_string_literal: true

# Personas de TMDB que el admin quitó manualmente del reparto de un contenido.
# El sync de metadatos no debe volver a añadirlas.
class CastMemberExclusion < ApplicationRecord
  belongs_to :content

  validates :tmdb_person_id, presence: true, uniqueness: { scope: :content_id }
end
