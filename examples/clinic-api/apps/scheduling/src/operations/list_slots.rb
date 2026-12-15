# frozen_string_literal: true

# Free slots of a doctor on a day: the working hours minus the appointments.
class Scheduling::ListSlots < Boto::Operation
  repositories :doctor_repository, :appointment_repository

  def call
    input => { doctor_id:, date:, now: }
    doctor = doctor_repository.find(doctor_id)
    return failure(:doctor_not_found, "doctor #{doctor_id} does not exist") unless doctor

    busy = appointment_repository.where(doctor_id:)
    Domain::FreeSlots.call(day: date, work_start: doctor.work_start, work_end: doctor.work_end,
                           slot_minutes: doctor.slot_minutes, busy:, now:)
  end
end
