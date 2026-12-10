# frozen_string_literal: true

# Deletes an appointment, which frees its slot. Returns the removed appointment.
class Scheduling::CancelAppointment < Boto::Operation
  def call
    appointment = Scheduling::AppointmentRepository.find(input)
    return failure(:appointment_not_found, "appointment #{input} does not exist") unless appointment

    Scheduling::AppointmentRepository.delete(input)
    appointment
  end
end
