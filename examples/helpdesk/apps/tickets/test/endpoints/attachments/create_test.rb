# frozen_string_literal: true

require "test_helper"

class Tickets::Attachments::CreateTest < Minitest::Test
  PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b
  TWO_MIB = 2 * 1024 * 1024

  def png(size = 64) = (PNG_SIGNATURE + ("\0" * (size - PNG_SIGNATURE.bytesize))).b

  def test_a_png_is_kept_as_metadata
    customer = new_user
    ticket = new_ticket(customer:)

    response = upload("/tickets/#{ticket.id}/attachments", content: png, token: token_for(customer))

    assert_equal 200, response.status
    assert_equal "image/png", json(response)["content_type"]
    assert_equal 64, json(response)["size"]
  end

  def test_a_file_whose_bytes_are_not_the_declared_type_is_422
    customer = new_user
    ticket = new_ticket(customer:)

    response = upload("/tickets/#{ticket.id}/attachments", content: "just text, not an image",
                                                          token: token_for(customer))

    assert_equal 422, response.status
  end

  def test_a_file_above_two_mib_is_422
    customer = new_user
    ticket = new_ticket(customer:)

    response = upload("/tickets/#{ticket.id}/attachments", content: png(TWO_MIB + 1), token: token_for(customer))

    assert_equal 422, response.status
  end

  def test_someone_elses_ticket_takes_no_file
    ticket = new_ticket

    response = upload("/tickets/#{ticket.id}/attachments", content: png, token: token_for(new_user))

    assert_equal 403, response.status
  end
end
