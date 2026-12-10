# frozen_string_literal: true

class Scheduling::V2::Doctors::Slots < Boto::Endpoint
  get "/doctors/:id/slots"
  param :id, Integer
  param :date, Date
  returns [Scheduling::SlotSchema]

  def call(id:, date:)
    result = Scheduling::ListSlots.call(doctor_id: id, date:, now: Time.now)
    return result.value if result.success?

    Scheduling::Errors::BookingFailure.raise_for(result.failure)
  end
end
