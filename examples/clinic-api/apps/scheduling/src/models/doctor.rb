# frozen_string_literal: true

class Scheduling::Doctor < Boto::Model
  field :name, String, max: 120
  belongs_to :specialty
  field :price, BigDecimal, precision: 8, scale: 2
  field :slot_minutes, Integer
  field :work_start, Integer
  field :work_end, Integer
end
