# frozen_string_literal: true

class Scheduling::AppointmentSchema < Boto::Schema
  field :id, Integer
  field :doctor_id, Integer
  field :patient_name, String, max: 120
  field :starts_at, Time
  field :ends_at, Time
  field :price, BigDecimal, precision: 8, scale: 2
end
