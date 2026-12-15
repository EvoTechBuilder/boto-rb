# frozen_string_literal: true

# Books one of the doctor's free slots. The start must be on the shift grid, so every start is aligned and the
# unique index on (doctor_id, starts_at) decides a race between two requests.
class Scheduling::BookAppointment < Boto::Operation
  repositories :doctor_repository, :appointment_repository

  def call
    input => { doctor_id:, patient_name:, starts_at:, now: }
    doctor = doctor_repository.find(doctor_id)
    return failure(:doctor_not_found, "doctor #{doctor_id} does not exist") unless doctor

    slot = grid_slot(doctor, starts_at, now)
    return failure(:not_a_slot, "#{starts_at.iso8601} is not a slot of the doctor's shift") unless slot

    checked = Domain::CheckBooking.call(starts_at: slot.starts_at, ends_at: slot.ends_at, busy: booked_for(doctor_id),
                                        now:)
    return checked if checked.failure?

    appointment_repository.create(doctor_id:, patient_name:, starts_at: slot.starts_at, ends_at: slot.ends_at,
                                  price: doctor.price)
  rescue Boto::Repository::UniqueViolation
    failure(:conflict, "time already booked")
  end

  private

  # Ignores the bookings: a start that is not on the grid is not a slot, whether it is free or not.
  def grid_slot(doctor, starts_at, now)
    day = starts_at.getutc.to_date
    Domain::FreeSlots.call(day:, work_start: doctor.work_start, work_end: doctor.work_end,
                           slot_minutes: doctor.slot_minutes, busy: [], now:).value.find { it.starts_at == starts_at }
  end

  def booked_for(doctor_id) = appointment_repository.where(doctor_id:)
end
