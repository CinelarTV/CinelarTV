# frozen_string_literal: true

class ProfileTasteProfile < ApplicationRecord
  belongs_to :profile

  def weights_for(key)
    (data[key.to_s] || {}).each_with_object({}) do |(id, weight), result|
      result[id.to_s] = weight.to_f
    end
  end
end
