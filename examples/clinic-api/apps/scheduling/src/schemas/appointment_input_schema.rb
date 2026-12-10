# frozen_string_literal: true

class Scheduling::AppointmentInputSchema < Boto::Schema
  field :doctor_id, Integer
  field :patient_name, String, max: 120
  field :starts_at, Time
end
