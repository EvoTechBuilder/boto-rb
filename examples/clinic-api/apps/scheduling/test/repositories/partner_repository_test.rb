# frozen_string_literal: true

require "test_helper"

class Scheduling::PartnerRepositoryTest < Minitest::Test
  def create_partner(digest:, revoked_at: nil)
    Scheduling::PartnerRepository.create(name: "Clinica X", key_digest: digest, demo: false, revoked_at:)
  end

  def test_create_and_find
    partner = create_partner(digest: Scheduling::Partners::Key.digest("key-a"))

    assert_equal "Clinica X", Scheduling::PartnerRepository.find(partner.id).name
  end

  def test_finds_an_active_partner_by_its_digest
    digest = Scheduling::Partners::Key.digest("key-b")
    partner = create_partner(digest:)

    assert_equal partner.id, Scheduling::PartnerRepository.find_active_by_digest(digest).id
  end

  def test_a_revoked_partner_is_not_found_by_its_digest
    digest = Scheduling::Partners::Key.digest("key-c")
    create_partner(digest:, revoked_at: Time.now)

    assert_nil Scheduling::PartnerRepository.find_active_by_digest(digest)
  end

  def test_an_unknown_digest_finds_nothing
    assert_nil Scheduling::PartnerRepository.find_active_by_digest(Scheduling::Partners::Key.digest("never-issued"))
  end
end
