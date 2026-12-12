# frozen_string_literal: true

class Scheduling::V2::Appointments::Show < Boto::Endpoint
  repository :appointment_repository
  get "/appointments/:id"
  param :id, Integer
  returns Scheduling::AppointmentSchema

  def call(id:)
    appointment_repository.find(id) or not_found
  end
end
