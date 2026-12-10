# frozen_string_literal: true

require "test_helper"

class Scheduling::PartnerTest < Minitest::Test
  def valid_attributes
    { name: "Clinica X", key_digest: "a" * 64, demo: false }
  end

  def test_builds_with_valid_attributes
    model = Scheduling::Partner.new(**valid_attributes)

    assert_equal valid_attributes, model.to_h.slice(*valid_attributes.keys)
  end

  def test_revoked_at_is_optional_and_empty_for_an_active_partner
    assert_nil Scheduling::Partner.new(**valid_attributes).revoked_at
  end

  def test_requires_name
    assert_raises(Boto::Model::Invalid) { Scheduling::Partner.new(**valid_attributes.except(:name)) }
  end

  def test_requires_key_digest
    assert_raises(Boto::Model::Invalid) { Scheduling::Partner.new(**valid_attributes.except(:key_digest)) }
  end

  def test_requires_demo
    assert_raises(Boto::Model::Invalid) { Scheduling::Partner.new(**valid_attributes.except(:demo)) }
  end

  def test_name_rejects_more_than_120_characters
    assert_raises(Boto::Model::Invalid) { Scheduling::Partner.new(**valid_attributes.merge(name: "x" * 121)) }
  end

  def test_key_digest_rejects_more_than_64_characters
    assert_raises(Boto::Model::Invalid) { Scheduling::Partner.new(**valid_attributes.merge(key_digest: "x" * 65)) }
  end
end
