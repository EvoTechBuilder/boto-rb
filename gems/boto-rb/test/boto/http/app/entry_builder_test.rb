# frozen_string_literal: true

require "test_helper"

module EntryBuilderFakes
  class Plain < Boto::Endpoint
    get "/plain"

    def call = { ok: true }
  end

  class Status < Boto::Schema
    field :state, String
  end

  class Updates < Boto::Endpoint
    get "/updates"
    events status: Status

    def call = nil
  end

  class Admin < Boto::Endpoint
    get "/admin"
    authorize { |user| user == "admin" }

    def call = { ok: true }
  end

  # Stands in for any plugin: the stack only needs it to answer call(env, app).
  class Passthrough < Boto::Plugin
    def call(env, app) = app.call(env)
  end
end

class Boto::AppEntryBuilderTest < Minitest::Test
  def test_plain_endpoint_has_no_guard_and_no_stack
    entry = build.entry_for(EntryBuilderFakes::Plain, [], ["GET", "/plain"], nil)

    assert_equal "/plain", entry.route
    assert_nil entry.guard
    assert_nil entry.handler
  end

  def test_entry_carries_the_event_schemas_of_a_streaming_endpoint
    entry = build.entry_for(EntryBuilderFakes::Updates, [], ["GET", "/updates"], nil)

    assert_equal({ status: EntryBuilderFakes::Status }, entry.events)
    assert_predicate entry.events, :frozen?
  end

  def test_entry_has_no_events_without_events_declaration
    assert_nil build.entry_for(EntryBuilderFakes::Plain, [], ["GET", "/plain"], nil).events
  end

  def test_authorize_without_the_auth_plugin_fails_at_boot
    error = assert_raises(ArgumentError) do
      build.entry_for(EntryBuilderFakes::Admin, [], ["GET", "/admin"], nil)
    end

    assert_equal "authorize needs the :auth plugin", error.message
  end

  def test_endpoint_without_body_has_no_form_files
    assert_nil build.form_files_for(EntryBuilderFakes::Plain)
  end

  def test_plugins_wrap_the_endpoint_in_a_stack_that_calls_the_runner
    received = []
    runner = lambda do |entry, path_params, _env|
      received << [entry.endpoint, path_params]
      [200, {}, []]
    end
    plugin = EntryBuilderFakes::Passthrough.new(env_name: "production")
    entry = build(runner: runner).entry_for(EntryBuilderFakes::Plain, [plugin], ["GET", "/plain"], nil)

    entry.handler.call({ "boto.path_params" => { id: 1 } })

    assert_equal [[EntryBuilderFakes::Plain, { id: 1 }]], received
  end

  private

  def build(runner: ->(*) { [200, {}, []] })
    Boto::App::EntryBuilder.new(
      endpoint_plugins: [], env_name: "production", env: nil, file_types: Boto::FormFile::TypeRegistry::DEFAULT,
      plugin_wrapper: nil, on_error: ->(error) { raise error }, runner: runner
    )
  end
end
