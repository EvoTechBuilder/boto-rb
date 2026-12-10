# frozen_string_literal: true

require "test_helper"

class Tickets::Tickets::IndexTest < Minitest::Test
  def test_a_customer_lists_only_its_own_tickets
    customer = new_user
    mine = new_ticket(customer:)
    new_ticket

    ids = json(http(:get, "/tickets", token: token_for(customer))).map { _1["id"] }

    assert_equal [mine.id], ids
  end

  def test_an_agent_lists_every_ticket
    agent = new_user(role: "agent")
    new_ticket
    new_ticket

    assert_equal 2, json(http(:get, "/tickets", token: token_for(agent))).size
  end
end
