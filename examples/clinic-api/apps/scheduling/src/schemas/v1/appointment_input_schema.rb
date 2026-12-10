# frozen_string_literal: true

class Scheduling::V1::AppointmentInputSchema < Boto::Schema
  TIME_PATTERN = /\A([01]\d|2[0-3]):[0-5]\d\z/

  field :doctor_id, Integer
  field :patient_name, String, max: 120
  field :date, Date
  field :time, String, pattern: TIME_PATTERN
end
