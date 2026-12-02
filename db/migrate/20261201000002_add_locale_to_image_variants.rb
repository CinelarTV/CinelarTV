# frozen_string_literal: true

class AddLocaleToImageVariants < ActiveRecord::Migration[7.2]
  def up
    add_column :image_variants, :locale, :string, default: "no_lang", null: false

    remove_index :image_variants, name: "idx_image_variants_on_lookup"
    add_index :image_variants,
              %i[imageable_type imageable_id image_type variant format locale],
              unique: true,
              name: "idx_image_variants_on_lookup_locale"
  end

  def down
    remove_index :image_variants, name: "idx_image_variants_on_lookup_locale"
    add_index :image_variants,
              %i[imageable_type imageable_id image_type variant format],
              unique: true,
              name: "idx_image_variants_on_lookup"

    remove_column :image_variants, :locale
  end
end
