# frozen_string_literal: true

class Scheduling::V2::Appointments::Destroy < Boto::Endpoint
  delete "/appointments/:id"
  param :id, Integer
  returns Scheduling::AppointmentSchema

  def call(id:)
    result = Scheduling::CancelAppointment.call(id)
    return result.value if result.success?

    Scheduling::Errors::BookingFailure.raise_for(result.failure)
  end
end
