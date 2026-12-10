# frozen_string_literal: true

# Free slots of a doctor on a day: the working hours minus the appointments.
class Scheduling::ListSlots < Boto::Operation
  def call
    input => {doctor_id:, date:, now:}
    doctor = Scheduling::DoctorRepository.find(doctor_id)
    return failure(:doctor_not_found, "doctor #{doctor_id} does not exist") unless doctor

    busy = Scheduling::AppointmentRepository.where(doctor_id:)
    Domain::FreeSlots.call(day: date, work_start: doctor.work_start, work_end: doctor.work_end,
                           slot_minutes: doctor.slot_minutes, busy:, now:)
  end
end
