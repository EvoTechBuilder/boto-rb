# frozen_string_literal: true

require "test_helper"

class Tickets::Tickets::ShowTest < Minitest::Test
  def test_a_customer_sees_its_own_ticket
    customer = new_user
    ticket = new_ticket(customer:)

    assert_equal 200, http(:get, "/tickets/#{ticket.id}", token: token_for(customer)).status
  end

  def test_a_customer_gets_403_for_someone_elses_ticket
    ticket = new_ticket
    other = new_user

    assert_equal 403, http(:get, "/tickets/#{ticket.id}", token: token_for(other)).status
  end

  def test_an_agent_sees_any_ticket
    agent = new_user(role: "agent")
    ticket = new_ticket

    assert_equal 200, http(:get, "/tickets/#{ticket.id}", token: token_for(agent)).status
  end

  def test_a_missing_ticket_is_403_like_someone_elses
    assert_equal 403, http(:get, "/tickets/999999", token: token_for(new_user)).status
  end
end
