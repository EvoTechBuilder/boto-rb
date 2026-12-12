# frozen_string_literal: true

# Obsolete: the specialty comes as its name, not as an id.
class Scheduling::V1::Doctors::Index < Boto::Endpoint
  repository :doctor_repository
  get "/doctors"
  returns [Scheduling::V1::DoctorSchema]

  def call
    doctor_repository.all(includes: :specialty).map { |doctor| doctor.to_h.merge(specialty: doctor.specialty.name) }
  end
end
