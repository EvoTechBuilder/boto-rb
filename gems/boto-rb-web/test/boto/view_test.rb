# frozen_string_literal: true

require "test_helper"

class ViewTest < Minitest::Test
  class ListEndpoint < Boto::Endpoint
    get "/items"
  end

  # Answers a fixed return, or raises a fixed error, and keeps the calls it got.
  class Invoker
    attr_reader :calls

    def initialize(answer = nil, error: nil)
      @answer = answer
      @error = error
      @calls = []
    end

    def call(klass, **params)
      @calls << [klass, params]
      raise @error if @error

      @answer
    end
  end

  class CountView < Boto::View
    state :count, Integer, default: 0

    def mount(value)
      self.count = value
    end
  end

  class ReloadView < Boto::View
    state :count, Integer, default: 0
    self.endpoint = ListEndpoint

    def mount(value)
      self.count = value
    end
  end

  class CallingView < Boto::View
    def mount(_value) = call_endpoint(ListEndpoint)
  end

  class ReloadingView < Boto::View
    def mount(_value) = reload
  end

  class PrintView < Boto::View
    layout :print
  end

  class InheritedPrintView < PrintView; end

  class BareView < Boto::View
    layout false
  end

  class ParamEndpoint < Boto::Endpoint
    get "/items/:id"
    param :id, Integer
    param :page, Integer, required: false
  end

  class ParamView < Boto::View
    self.endpoint = ParamEndpoint
  end

  def test_build_mounts_the_value_and_keeps_no_change
    view = CountView.build(3)

    assert_equal 3, view.count
    assert_empty view.changed_states
  end

  def test_the_layout_is_application_unless_declared
    assert_equal :application, Boto::View.layout
    assert_equal :print, PrintView.layout
    assert_equal :print, InheritedPrintView.layout
    assert_equal false, BareView.layout
  end

  def test_the_layout_must_be_a_symbol_or_false
    assert_raises(ArgumentError) { Class.new(Boto::View) { layout "print" } }
  end

  def test_call_endpoint_answers_the_return_of_the_invoker
    invoker = Invoker.new([{ id: 1 }])
    view = CountView.build(0, invoker:)

    assert_equal [{ id: 1 }], view.call_endpoint(ListEndpoint, page: 2)
    assert_equal [[ListEndpoint, { page: 2 }]], invoker.calls
  end

  def test_a_422_becomes_an_endpoint_error_with_the_messages_of_each_param
    errors = [{ param: "name", message: "is required" }, { param: "price", message: "must be positive" }]
    view = CountView.build(0, invoker: Invoker.new(error: Boto::Error::Unprocessable.new(errors)))

    error = assert_raises(Boto::View::EndpointError) { view.call_endpoint(ListEndpoint) }

    assert_equal 422, error.status
    assert_equal ["is required", "must be positive"], error.messages
  end

  def test_a_403_becomes_an_endpoint_error_with_its_detail
    view = CountView.build(0, invoker: Invoker.new(error: Boto::Error::Forbidden.new("no access")))

    error = assert_raises(Boto::View::EndpointError) { view.call_endpoint(ListEndpoint) }

    assert_equal 403, error.status
    assert_equal ["no access"], error.messages
  end

  def test_reload_runs_the_endpoint_of_the_view_and_mounts_its_return
    invoker = Invoker.new(7)
    view = ReloadView.build(1, invoker:)

    view.reload

    assert_equal 7, view.count
    assert_equal [[ListEndpoint, {}]], invoker.calls
  end

  def test_call_endpoint_inside_mount_is_refused
    error = assert_raises(ArgumentError) { CallingView.build(0, invoker: Invoker.new) }

    assert_includes error.message, "call_endpoint inside mount"
  end

  def test_reload_inside_mount_is_refused
    assert_raises(ArgumentError) { ReloadingView.build(0, invoker: Invoker.new) }
  end

  def test_call_endpoint_without_an_invoker_is_refused_with_a_message
    error = assert_raises(ArgumentError) { CountView.new({}).call_endpoint(ListEndpoint) }

    assert_includes error.message, "no endpoint invoker"
  end

  def test_a_view_has_no_request_env_or_principal
    %i[env request principal cookies set_cookie].each do |name|
      refute_respond_to CountView.build(0), name
    end
  end

  def test_the_params_of_the_endpoint_are_the_inputs_of_the_view
    view = ParamView.build({}, params: { id: 7, page: nil })

    assert_equal %i[id page], ParamView.params.names
    assert_equal 7, view.id
    assert_nil view.page
  end

  def test_instance_for_coerces_the_params_without_a_mount
    view = ParamView.instance_for(id: "7")

    assert_equal 7, view.id
  end

  def test_reload_runs_the_endpoint_with_the_params_of_the_view
    invoker = Invoker.new({})
    ParamView.build({}, invoker:, params: { id: 7 }).reload

    assert_equal [[ParamEndpoint, { id: 7 }]], invoker.calls
  end

  def test_refresh_of_a_view_is_its_reload
    view = ReloadView.build(1, invoker: Invoker.new(7))

    view.refresh

    assert_equal 7, view.count
  end

  def test_attach_invoker_gives_the_view_the_invoker_of_a_request
    invoker = Invoker.new([])
    view = CallingView.new({}, {}).attach_invoker(invoker)

    view.call_endpoint(ListEndpoint)

    assert_equal [[ListEndpoint, {}]], invoker.calls
  end

  def test_an_endpoint_param_named_like_a_view_method_stops_the_boot
    endpoint = Class.new(Boto::Endpoint) { param :reload, Integer }
    view = Class.new(Boto::View)

    error = assert_raises(ArgumentError) { view.endpoint = endpoint }

    assert_match(/param reload clashes/, error.message)
  end

  def test_binding_the_endpoint_again_keeps_the_param_readers
    endpoint = Class.new(Boto::Endpoint) { param :id, Integer }
    view = Class.new(Boto::View)

    view.endpoint = endpoint
    view.endpoint = endpoint

    assert view.method_defined?(:id)
  end
end
