# frozen_string_literal: true

class Scheduling::V1::DoctorSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :specialty, String, max: 120
  field :price, BigDecimal, precision: 8, scale: 2
  field :slot_minutes, Integer
  field :work_start, Integer
  field :work_end, Integer
end
