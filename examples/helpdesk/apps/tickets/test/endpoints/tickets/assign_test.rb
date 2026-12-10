# frozen_string_literal: true

require "test_helper"

class Tickets::Tickets::AssignTest < Minitest::Test
  def test_an_agent_takes_an_open_ticket_and_it_moves_to_in_progress
    agent = new_user(role: "agent")
    ticket = new_ticket

    response = http(:post, "/tickets/#{ticket.id}/assign", token: token_for(agent))

    assert_equal 200, response.status
    assert_equal agent.id, json(response)["agent_id"]
    assert_equal "in_progress", json(response)["status"]
  end

  def test_a_customer_cannot_take_a_ticket
    ticket = new_ticket

    assert_equal 403, http(:post, "/tickets/#{ticket.id}/assign", token: token_for(new_user)).status
  end

  def test_taking_a_missing_ticket_is_404
    agent = new_user(role: "agent")

    assert_equal 404, http(:post, "/tickets/999999/assign", token: token_for(agent)).status
  end
end
