# frozen_string_literal: true

require "test_helper"

class Tickets::Tickets::CreateTest < Minitest::Test
  def body = { subject: "Sem internet", priority: "high", text: "Caiu agora" }

  def test_a_customer_opens_a_ticket_of_its_own
    customer = new_user

    response = http(:post, "/tickets", body:, token: token_for(customer))

    assert_equal 200, response.status
    assert_equal customer.id, json(response)["customer_id"]
    assert_equal "open", json(response)["status"]
  end

  def test_an_agent_cannot_open_a_ticket
    agent = new_user(role: "agent")

    assert_equal 403, http(:post, "/tickets", body:, token: token_for(agent)).status
  end

  def test_a_request_without_token_is_401
    assert_equal 401, http(:post, "/tickets", body:).status
  end

  def test_an_unknown_priority_is_422
    response = http(:post, "/tickets", body: body.merge(priority: "urgent"), token: token_for(new_user))

    assert_equal 422, response.status
  end
end
