# frozen_string_literal: true

class Scheduling::AppointmentRepository < Boto::Repository
  entity Scheduling::Appointment
  table :appointments
end
