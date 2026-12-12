# frozen_string_literal: true

class Scheduling::V2::Specialties::Index < Boto::Endpoint
  repository :specialty_repository
  get "/specialties"
  returns [Scheduling::SpecialtySchema]

  def call
    specialty_repository.all
  end
end
