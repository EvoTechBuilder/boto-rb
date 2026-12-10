# frozen_string_literal: true

class Scheduling::V2::Specialties::Index < Boto::Endpoint
  get "/specialties"
  returns [Scheduling::SpecialtySchema]

  def call
    Scheduling::SpecialtyRepository.all
  end
end
