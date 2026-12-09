# frozen_string_literal: true

module Admin
  class PeopleController < Admin::BaseController
    before_action :set_person, only: %i[show update destroy avatar destroy_avatar]

    def index
      people = Person.order(:name)
      people = people.search(params[:q]) if params[:q].present?
      people = people.where(tmdb_id: nil) if params[:manual] == "1"
      page = [params[:page].to_i, 1].max
      per_page = params[:per_page].blank? ? 25 : params[:per_page].to_i.clamp(1, 100)

      total = people.count
      people = people.offset((page - 1) * per_page).limit(per_page)

      render json: {
        data: people.map(&:as_json),
        meta: { page: page, per_page: per_page, total: total }
      }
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

    private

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
