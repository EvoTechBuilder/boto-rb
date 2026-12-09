# frozen_string_literal: true

require "test_helper"

module SourceTest
  # Runs the endpoints of a source the way the request's invoker does: it records the call and answers with the block.
  class FakeInvoker
    attr_reader :calls

    def initialize(&answer)
      @answer = answer
      @calls = []
    end

    def call(klass, **params)
      @calls << [klass, params]
      @answer.call(params)
    end
  end

  class Show < Boto::Endpoint
    get "/tickets/:ticket_id/history"
    param :ticket_id, Integer
    param :limit, Integer, required: false

    def call(ticket_id:, limit: nil) = "history #{ticket_id} #{limit}"
  end

  class Panel < Boto::Component
    selector "source-test-panel"
    input :ticket_id, Integer
    state :text, String, default: "none"
    source Show, ticket_id: :ticket_id

    def mount(value) = self.text = value
  end

  class FixedPanel < Boto::Component
    selector "source-test-fixed"
    input :ticket_id, Integer
    state :text, String, default: "none"
    source Show, ticket_id: :ticket_id, limit: 5

    def mount(value) = self.text = value
  end

  class PlainPanel < Boto::Component
    selector "source-test-plain"
    state :text, String, default: "none"

    def mount(*args) = self.text = args.inspect
  end

  class SourceTestCase < Minitest::Test
    def answer_with(text = "ok") = FakeInvoker.new { |params| "#{text} #{params[:ticket_id]}" }

    def build(klass, invoker:, **attrs) = klass.build(invoker:, **attrs)
  end

  class DeclarationTest < SourceTestCase
    def test_declaring_a_second_source_is_refused
      error = assert_raises(ArgumentError) do
        Class.new(Boto::Component) do
          source Show, ticket_id: :ticket_id
          source Show, ticket_id: :ticket_id
        end
      end

      assert_includes error.message, "source twice"
    end

    def test_the_source_keeps_the_endpoint_and_the_mapping
      source = Panel.definition.source

      assert_equal Show, source.endpoint
      assert_equal({ ticket_id: :ticket_id }, source.mapping)
    end
  end

  class MountTest < SourceTestCase
    def test_mount_receives_the_return_of_the_endpoint
      invoker = answer_with("history")
      panel = build(Panel, invoker:, ticket_id: 3)

      assert_equal "history 3", panel.text
    end

    def test_an_input_becomes_the_param_of_the_endpoint
      invoker = answer_with

      build(Panel, invoker:, ticket_id: 3)

      assert_equal [[Show, { ticket_id: 3 }]], invoker.calls
    end

    def test_a_fixed_value_is_passed_as_it_is
      invoker = FakeInvoker.new { |params| "limit #{params[:limit]}" }

      panel = build(FixedPanel, invoker:, ticket_id: 3)

      assert_equal({ ticket_id: 3, limit: 5 }, invoker.calls.first.last)
      assert_equal "limit 5", panel.text
    end

    def test_a_component_without_source_mounts_with_no_argument
      panel = PlainPanel.build

      assert_equal "[]", panel.text
    end

    def test_a_source_without_invoker_is_refused
      error = assert_raises(ArgumentError) { Panel.build(ticket_id: 3) }

      assert_includes error.message, "endpoint invoker"
    end

    def test_the_error_of_the_endpoint_goes_to_the_caller
      invoker = FakeInvoker.new { raise Boto::Error::Forbidden }

      assert_raises(Boto::Error::Forbidden) { build(Panel, invoker:, ticket_id: 3) }
    end
  end

  class RefreshTest < SourceTestCase
    def test_refresh_runs_the_endpoint_again_with_the_inputs_and_mounts_it
      first = answer_with("first")
      panel = build(Panel, invoker: first, ticket_id: 3)
      second = answer_with("second")
      panel.attach_invoker(second)

      panel.refresh

      assert_equal [[Show, { ticket_id: 3 }]], second.calls
      assert_equal "second 3", panel.text
    end

    def test_a_failing_refresh_keeps_the_state_of_the_component
      panel = build(Panel, invoker: answer_with("before"), ticket_id: 3)
      panel.attach_invoker(FakeInvoker.new { raise Boto::Error::NotFound, "gone" })

      assert_raises(Boto::Error::NotFound) { panel.refresh }
      assert_equal "before 3", panel.text
    end
  end
end
