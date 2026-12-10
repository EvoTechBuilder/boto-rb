# frozen_string_literal: true

require "test_helper"

class Tickets::Messages::CreateTest < Minitest::Test
  def test_the_customer_replies_on_its_ticket
    customer = new_user
    ticket = new_ticket(customer:)

    response = http(:post, "/tickets/#{ticket.id}/messages", body: { text: "Obrigado" }, token: token_for(customer))

    assert_equal 200, response.status
    assert_equal customer.id, json(response)["author_id"]
  end

  def test_a_closed_ticket_takes_no_more_messages
    customer = new_user
    ticket = new_ticket(customer:, status: "closed")

    response = http(:post, "/tickets/#{ticket.id}/messages", body: { text: "Ainda?" }, token: token_for(customer))

    assert_equal 409, response.status
  end

  def test_a_customer_cannot_reply_on_someone_elses_ticket
    ticket = new_ticket

    response = http(:post, "/tickets/#{ticket.id}/messages", body: { text: "Oi" }, token: token_for(new_user))

    assert_equal 403, response.status
  end
end
