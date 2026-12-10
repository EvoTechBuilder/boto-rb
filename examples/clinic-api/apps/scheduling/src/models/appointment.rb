# frozen_string_literal: true

class Scheduling::Appointment < Boto::Model
  belongs_to :doctor
  field :patient_name, String, max: 120
  field :starts_at, Time
  field :ends_at, Time
  field :price, BigDecimal, precision: 8, scale: 2
end
