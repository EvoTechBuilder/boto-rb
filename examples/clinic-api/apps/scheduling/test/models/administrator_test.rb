# frozen_string_literal: true

require "test_helper"

class Scheduling::AdministratorTest < Minitest::Test
  def valid_attributes
    { email: "admin@example.test", password_digest: "x" * 64, demo: false }
  end

  def test_builds_with_valid_attributes
    model = Scheduling::Administrator.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_email
    assert_raises(Boto::Model::Invalid) { Scheduling::Administrator.new(**valid_attributes.except(:email)) }
  end

  def test_requires_password_digest
    assert_raises(Boto::Model::Invalid) { Scheduling::Administrator.new(**valid_attributes.except(:password_digest)) }
  end

  def test_email_rejects_more_than_255_characters
    assert_raises(Boto::Model::Invalid) { Scheduling::Administrator.new(**valid_attributes.merge(email: "x" * 256)) }
  end
end
