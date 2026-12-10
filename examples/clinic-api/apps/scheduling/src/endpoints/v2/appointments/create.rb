# frozen_string_literal: true

class Scheduling::V2::Appointments::Create < Boto::Endpoint
  post "/appointments"
  body Scheduling::AppointmentInputSchema
  returns Scheduling::AppointmentSchema

  def call(body:)
    result = Scheduling::BookAppointment.call(body.to_h.merge(now: Time.now))
    return result.value if result.success?

    Scheduling::Errors::BookingFailure.raise_for(result.failure)
  end
end
