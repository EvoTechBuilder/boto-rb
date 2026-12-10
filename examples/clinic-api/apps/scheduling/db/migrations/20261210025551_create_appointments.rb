# frozen_string_literal: true

Boto::Migration.define do
  create_table :appointments, timestamps: false do |t|
    t.references :doctor
    t.string :patient_name, null: false, size: 120
    t.time :starts_at, null: false
    t.time :ends_at, null: false
    t.decimal :price, null: false, precision: 8, scale: 2
    # Two bookings of one doctor cannot share a start: this closes the race between two requests.
    t.index %i[doctor_id starts_at], unique: true
  end
end
