# frozen_string_literal: true

require "test_helper"

class Scheduling::AppointmentTest < Minitest::Test
  def valid_attributes
    {
      doctor_id: 1,
      patient_name: "x",
      starts_at: Time.utc(2026, 1, 1),
      ends_at: Time.utc(2026, 1, 1),
      price: BigDecimal("1.5"),
    }
  end

  def test_builds_with_valid_attributes
    model = Scheduling::Appointment.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_doctor_id
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.except(:doctor_id)) }
  end

  def test_requires_patient_name
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.except(:patient_name)) }
  end

  def test_requires_starts_at
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.except(:starts_at)) }
  end

  def test_requires_ends_at
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.except(:ends_at)) }
  end

  def test_requires_price
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.except(:price)) }
  end

  def test_patient_name_rejects_more_than_120_characters
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.merge(patient_name: "x" * 121)) }
  end

  def test_price_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Scheduling::Appointment.new(**valid_attributes.merge(price: "1")) }
  end
end
