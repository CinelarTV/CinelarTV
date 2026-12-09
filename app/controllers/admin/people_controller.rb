# frozen_string_literal: true

module Admin
  class PeopleController < Admin::BaseController
    before_action :set_person, only: %i[show update destroy avatar destroy_avatar sync_avatar merge]

    def index
      respond_to do |format|
        format.html { render "application/index" }
        format.json do
          people = Person.order(:name).includes(:image_variants)
          people = people.search(params[:q]) if params[:q].present?
          people = people.manual if params[:manual] == "1"
          people = people.from_tmdb if params[:source] == "tmdb"
          people = people.with_avatar if params[:avatar] == "with"
          people = people.where.not(id: people.with_avatar.select(:id)) if params[:avatar] == "without"
          page = [params[:page].to_i, 1].max
          per_page = params[:per_page].blank? ? 25 : params[:per_page].to_i.clamp(1, 100)

          total = people.count
          people = people.offset((page - 1) * per_page).limit(per_page)

          render json: {
            data: people.map(&:as_json),
            meta: { page: page, per_page: per_page, total: total }
          }
        end
      end
    end

    def show
      render json: { data: @person.as_json }
    end

    def create
      @person = Person.new(person_params)

      if @person.save
        render json: { data: @person.as_json, message: "Person created successfully" }, status: :created
      else
        render json: { errors: @person.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def update
      if @person.update(person_params)
        render json: { data: @person.as_json, message: "Person updated successfully" }
      else
        render json: { errors: @person.errors.full_messages }, status: :unprocessable_entity
      end
    end

    def destroy
      if @person.destroy
        render json: { message: "Person deleted successfully" }
      else
        render json: { errors: @person.errors.full_messages }, status: :unprocessable_entity
      end
    end

    # Sube (o reemplaza) el avatar local de la persona.
    def avatar
      uploaded = params[:avatar] || params[:file] || params[:image]
      unless uploaded.is_a?(ActionDispatch::Http::UploadedFile)
        return render json: { error: "Avatar file is required" }, status: :unprocessable_entity
      end

      temp_file = save_temp_file(uploaded)
      ImageProcessingJob.perform_async("Person", @person.id, Person::AVATAR_IMAGE_TYPE, temp_file)

      render json: { data: @person.as_json, message: "Avatar upload queued" }, status: :accepted
    end

    def destroy_avatar
      @person.image_variants.where(image_type: Person::AVATAR_IMAGE_TYPE).destroy_all
      @person.update!(profile_path: nil) if @person.profile_path.present? && @person.manual?

      render json: { data: @person.as_json, message: "Avatar removed" }
    end

    # Descarga (o reemplaza) el avatar desde TMDB si la persona tiene profile_path.
    def sync_avatar
      if @person.profile_path.blank?
        return render json: { error: "Person has no TMDB profile path" }, status: :unprocessable_entity
      end

      queued = TmdbAvatarFetcher.new(@person).call(force: true)
      if queued
        render json: { data: @person.as_json, message: "Avatar download queued" }, status: :accepted
      else
        render json: { error: "Could not download avatar from TMDB" }, status: :unprocessable_entity
      end
    end

    # Fusiona otra persona (duplicada) en esta: mueve su reparto, rellena huecos y la borra.
    def merge
      target = Person.find_by(id: params[:target_id])
      return render json: { error: "target_id is required" }, status: :unprocessable_entity if target.nil?

      if target.id == @person.id
        return render json: { error: "Cannot merge a person into itself" },
                      status: :unprocessable_entity
      end

      ActiveRecord::Base.transaction do
        move_cast_members(target)
        move_avatar_variants(target)
        fill_blank_fields_from(target)
        @person.destroy!
      end

      render json: { data: target.as_json, message: "People merged successfully" }
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    private

    def move_cast_members(target)
      @person.cast_members.find_each do |cast_member|
        if CastMember.exists?(content_id: cast_member.content_id, person_id: target.id)
          cast_member.destroy!
        else
          cast_member.update!(person_id: target.id)
        end
      end
    end

    def move_avatar_variants(target)
      return if target.image_variants.where(image_type: Person::AVATAR_IMAGE_TYPE).exists?

      @person.image_variants.where(image_type: Person::AVATAR_IMAGE_TYPE)
             .update_all(imageable_id: target.id)
    end

    def fill_blank_fields_from(target)
      %i[biography birthday deathday place_of_birth gender popularity profile_path known_for_department].each do |field|
        if target.public_send(field).blank? && @person.public_send(field).present?
          target.public_send("#{field}=",
                             @person.public_send(field))
        end
      end
      target.tmdb_id = @person.tmdb_id if target.tmdb_id.blank? && @person.tmdb_id.present?
      target.save! if target.changed?
    end

    def set_person
      @person = Person.find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Person not found" }, status: :not_found
    end

    def person_params
      permitted = params.require(:person).permit(
        :tmdb_id, :name, :profile_path, :known_for_department,
        :biography, :birthday, :deathday, :place_of_birth, :gender, :popularity
      )
      permitted[:tmdb_id] = nil if permitted[:tmdb_id].blank?
      permitted
    end

    def save_temp_file(uploaded_file)
      temp_dir = Rails.root.join("tmp", "uploads")
      FileUtils.mkdir_p(temp_dir)

      temp_file = File.join(temp_dir, "#{SecureRandom.uuid}_#{uploaded_file.original_filename}")
      File.binwrite(temp_file, uploaded_file.read)
      temp_file
    end
  end
end
