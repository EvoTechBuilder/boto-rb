# frozen_string_literal: true

# Obsolete: the date and the time come apart, and the operation takes one starts_at.
class Scheduling::V1::Appointments::Create < Boto::Endpoint
  post "/appointments"
  body Scheduling::V1::AppointmentInputSchema
  returns Scheduling::AppointmentSchema

  def call(body:)
    result = Scheduling::BookAppointment.call(
      doctor_id: body.doctor_id, patient_name: body.patient_name, starts_at: starts_at(body), now: Time.now
    )
    return result.value if result.success?

    Scheduling::Errors::BookingFailure.raise_for(result.failure)
  end

  private

  def starts_at(body)
    hour, minute = body.time.split(":").map(&:to_i)
    Time.utc(body.date.year, body.date.month, body.date.day, hour, minute)
  end
end
