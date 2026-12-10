# frozen_string_literal: true

class Scheduling::V2::Appointments::Show < Boto::Endpoint
  get "/appointments/:id"
  param :id, Integer
  returns Scheduling::AppointmentSchema

  def call(id:)
    Scheduling::AppointmentRepository.find(id) or not_found
  end
end
