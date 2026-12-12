# frozen_string_literal: true

class Scheduling::V2::Doctors::Index < Boto::Endpoint
  repository :doctor_repository
  get "/doctors"
  param :specialty_id, Integer, required: false
  returns [Scheduling::DoctorSchema]

  def call(specialty_id: nil)
    doctor_repository.where(**{ specialty_id: }.compact)
  end
end
