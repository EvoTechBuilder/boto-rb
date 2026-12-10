# frozen_string_literal: true

require "test_helper"

class Scheduling::Partners::IssueTest < Minitest::Test
  def test_returns_the_partner_and_its_key_once
    issued = Scheduling::Partners::Issue.call("Clinica Sul").value

    assert_equal "Clinica Sul", issued[:name]
    assert_operator issued[:key].length, :>=, 40
  end

  def test_the_database_keeps_only_the_digest_of_the_key
    issued = Scheduling::Partners::Issue.call("Clinica Sul").value

    stored = Scheduling::PartnerRepository.find(issued[:id])
    assert_equal Scheduling::Partners::Key.digest(issued[:key]), stored.key_digest
    refute_equal issued[:key], stored.key_digest
    refute stored.demo
  end

  def test_the_issued_key_finds_the_partner
    issued = Scheduling::Partners::Issue.call("Clinica Sul").value

    found = Scheduling::PartnerRepository.find_active_by_digest(Scheduling::Partners::Key.digest(issued[:key]))

    assert_equal issued[:id], found.id
  end
end
