# frozen_string_literal: true

require "test_helper"

# A cookie parameter is sent by the browser on its own, so the generated client never takes it as an argument.
class TypeScriptCookiesTest < Minitest::Test
  ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
  PAGE = { "name" => "page", "in" => "query", "required" => false, "schema" => { "type" => "integer" } }.freeze
  SESSION = { "name" => "session", "in" => "cookie", "required" => false, "schema" => { "type" => "string" } }.freeze
  OBJECT_RESPONSE = { "200" => { "description" => "ok",
                                 "content" => { "application/json" => { "schema" => { "type" => "object" } } } } }.freeze
  STREAM_RESPONSE = { "200" => { "description" => "ok",
                                 "content" => { "text/event-stream" => { "schema" => { "type" => "string" } } } } }.freeze
  EVENTS = { "status" => { "type" => "object" } }.freeze

  def test_cookie_is_not_an_argument_next_to_a_query_param
    source = client_of(document("UsersShow", [ID, PAGE, SESSION]))

    assert_includes source, "usersShow: ({ id, page }: { id: number; page?: number }) =>"
    assert_includes source, "{ query: { page } }),"
    refute_includes source, "session"
  end

  def test_operation_with_only_a_cookie_takes_no_argument
    source = client_of(document("Me", [SESSION], path: "/me"))

    assert_includes source, "me: () =>"
    refute_includes source, "session"
  end

  def test_subscribe_leaves_the_cookie_out_of_its_params
    source = client_of(document("OrdersUpdates", [ID, SESSION], path: "/orders/{id}/events", events: EVENTS))

    assert_includes source, "subscribe: ({ id }: { id: number }, handlers: { status?: (data: {}) => void }, " \
                            "options?: SubscribeOptions): Subscription =>"
    refute_includes source, "session"
  end

  def test_operation_without_cookies_keeps_its_arguments
    source = client_of(document("UsersShow", [ID, PAGE]))

    assert_includes source, "usersShow: ({ id, page }: { id: number; page?: number }) =>"
  end

  private

  def document(operation_id, parameters, path: "/users/{id}", events: nil)
    operation = { "operationId" => operation_id, "parameters" => parameters,
                  "responses" => events ? STREAM_RESPONSE : OBJECT_RESPONSE }
    operation["x-boto-events"] = events if events
    { "openapi" => "3.1.0", "info" => { "title" => "pedidos", "version" => "1" },
      "paths" => { path => { "get" => operation } } }
  end

  def client_of(document)
    Boto::CLI::Frontend::TypeScriptClient.new(document, ref: "pedidos").files.fetch("client.ts")
  end
end
