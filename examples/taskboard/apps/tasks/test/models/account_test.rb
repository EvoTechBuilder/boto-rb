# frozen_string_literal: true

require "test_helper"

class Tasks::AccountTest < Minitest::Test
  def valid_attributes
    {
      name: "x",
      email: "x",
      password_digest: "x",
      demo: true,
    }
  end

  def test_builds_with_valid_attributes
    model = Tasks::Account.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_requires_name
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.except(:name)) }
  end

  def test_requires_email
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.except(:email)) }
  end

  def test_requires_password_digest
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.except(:password_digest)) }
  end

  def test_requires_demo
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.except(:demo)) }
  end

  def test_name_rejects_more_than_120_characters
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.merge(name: "x" * 121)) }
  end

  def test_email_rejects_more_than_255_characters
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.merge(email: "x" * 256)) }
  end

  def test_password_digest_rejects_more_than_255_characters
    assert_raises(Boto::Model::Invalid) { Tasks::Account.new(**valid_attributes.merge(password_digest: "x" * 256)) }
  end
end
