# frozen_string_literal: true

# Deletes an appointment, which frees its slot. Returns the removed appointment.
class Scheduling::CancelAppointment < Boto::Operation
  repository :appointment_repository

  def call
    appointment = appointment_repository.find(input)
    return failure(:appointment_not_found, "appointment #{input} does not exist") unless appointment

    appointment_repository.delete(input)
    appointment
  end
end
