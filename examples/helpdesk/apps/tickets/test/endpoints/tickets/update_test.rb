# frozen_string_literal: true

require "test_helper"

class Tickets::Tickets::UpdateTest < Minitest::Test
  def test_an_agent_changes_the_status
    agent = new_user(role: "agent")
    ticket = new_ticket

    response = http(:patch, "/tickets/#{ticket.id}", body: { status: "closed" }, token: token_for(agent))

    assert_equal 200, response.status
    assert_equal "closed", json(response)["status"]
  end

  def test_a_customer_cannot_change_the_status
    customer = new_user
    ticket = new_ticket(customer:)

    response = http(:patch, "/tickets/#{ticket.id}", body: { status: "closed" }, token: token_for(customer))

    assert_equal 403, response.status
  end

  def test_an_unknown_status_is_422
    agent = new_user(role: "agent")
    ticket = new_ticket

    assert_equal 422, http(:patch, "/tickets/#{ticket.id}", body: { status: "lost" }, token: token_for(agent)).status
  end
end
