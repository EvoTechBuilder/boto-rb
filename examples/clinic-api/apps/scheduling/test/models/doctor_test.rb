# frozen_string_literal: true

require "test_helper"

class Scheduling::DoctorTest < Minitest::Test
  def valid_attributes
    {
      name: "x",
      specialty_id: 1,
      price: BigDecimal("1.5"),
      slot_minutes: 1,
      work_start: 1,
      work_end: 1,
    }
  end

  def test_builds_with_valid_attributes
    model = Scheduling::Doctor.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_name
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.except(:name)) }
  end

  def test_requires_specialty_id
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.except(:specialty_id)) }
  end

  def test_requires_price
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.except(:price)) }
  end

  def test_requires_slot_minutes
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.except(:slot_minutes)) }
  end

  def test_requires_work_start
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.except(:work_start)) }
  end

  def test_requires_work_end
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.except(:work_end)) }
  end

  def test_name_rejects_more_than_120_characters
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.merge(name: "x" * 121)) }
  end

  def test_price_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.merge(price: "1")) }
  end

  def test_slot_minutes_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.merge(slot_minutes: "1")) }
  end

  def test_work_start_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.merge(work_start: "1")) }
  end

  def test_work_end_rejects_a_string
    assert_raises(Boto::Model::Invalid) { Scheduling::Doctor.new(**valid_attributes.merge(work_end: "1")) }
  end
end
