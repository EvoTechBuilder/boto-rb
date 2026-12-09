# frozen_string_literal: true

require "test_helper"

module SourceCheckTest
  # Answers the entries the endpoints would have in an app: only the endpoints listed are registered.
  class FakeBuilder
    Entry = Data.define(:events, :return_schema)

    def initialize(entries)
      @entries = entries
    end

    def endpoint_entry(endpoint_class) = @entries[endpoint_class]
  end

  class Show < Boto::Endpoint
    get "/checks/tickets/:ticket_id"
    param :ticket_id, Integer
  end

  class Create < Boto::Endpoint
    post "/checks/tickets"
    param :ticket_id, Integer
  end

  class Optional < Boto::Endpoint
    get "/checks/optional"
    param :ticket_id, Integer
    param :limit, Integer, required: false
  end

  class Stream < Boto::Endpoint
    get "/checks/stream"
    param :ticket_id, Integer
  end

  class Unregistered < Boto::Endpoint
    get "/checks/unregistered"
    param :ticket_id, Integer
  end

  READ = FakeBuilder::Entry.new(events: nil, return_schema: Object)
  NO_RETURN = FakeBuilder::Entry.new(events: nil, return_schema: nil)
  EVENTS = FakeBuilder::Entry.new(events: { tick: Object }, return_schema: Object)
  FULL = { Show => READ, Create => READ, Optional => READ, Stream => EVENTS }.freeze

  class CheckTest < Minitest::Test
    # A component whose inputs are the names given, with the source declared on it: the check runs on it at boot.
    def component(endpoint, mapping, inputs: [:ticket_id])
      Class.new(Boto::Component) do
        inputs.each { input _1, Integer }
        source endpoint, **mapping
      end
    end

    def refused(entries, component)
      error = assert_raises(Boto::Web::RegistryError) { Boto::Web::SourceCheck.new(FakeBuilder.new(entries)).call(component) }
      error.message
    end

    def accepted(component, entries: FULL)
      Boto::Web::SourceCheck.new(FakeBuilder.new(entries)).call(component)
    end

    def test_a_valid_source_passes
      accepted(component(Show, { ticket_id: :ticket_id }))
    end

    def test_a_component_without_source_passes
      accepted(Class.new(Boto::Component))
    end

    def test_an_optional_param_needs_no_mapping
      accepted(component(Optional, { ticket_id: :ticket_id }))
    end

    def test_a_fixed_value_maps_a_required_param
      accepted(component(Show, { ticket_id: 7 }, inputs: []))
    end

    def test_refuses_an_endpoint_that_is_not_of_the_app
      message = refused({}, component(Unregistered, { ticket_id: :ticket_id }))

      assert_includes message, "SourceCheckTest::Unregistered"
      assert_includes message, "not an endpoint of this app"
    end

    def test_refuses_a_write_endpoint
      message = refused(FULL, component(Create, { ticket_id: :ticket_id }))

      assert_includes message, "SourceCheckTest::Create"
      assert_includes message, "POST"
    end

    def test_refuses_an_endpoint_without_returns
      message = refused({ Show => NO_RETURN }, component(Show, { ticket_id: :ticket_id }))

      assert_includes message, "needs returns"
    end

    def test_refuses_an_endpoint_with_events
      message = refused(FULL, component(Stream, { ticket_id: :ticket_id }))

      assert_includes message, "declares events"
    end

    def test_refuses_a_required_param_that_is_not_mapped
      message = refused(FULL, component(Show, {}, inputs: []))

      assert_includes message, "needs the param ticket_id"
    end

    def test_refuses_a_mapping_to_a_param_the_endpoint_does_not_declare
      message = refused(FULL, component(Show, { ticket_id: :ticket_id, other: :ticket_id }))

      assert_includes message, "has no param other"
    end

    def test_refuses_a_mapping_to_an_input_the_component_does_not_declare
      message = refused(FULL, component(Show, { ticket_id: :missing }, inputs: []))

      assert_includes message, "the input missing"
    end
  end
end
