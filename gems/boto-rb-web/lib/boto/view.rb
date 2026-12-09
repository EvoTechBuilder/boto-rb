# frozen_string_literal: true

module Boto
  # The view of an endpoint (proposal 0058): a component that shows what the endpoint returns. It has no route. The
  # endpoint it mirrors runs with its plugins, auth and params, and the web renders the view from that return.
  class View < Component
    DEFAULT_LAYOUT = :application
    LAYOUT_MESSAGE = "layout must be a Symbol or false"
    NO_INPUTS = {}.freeze
    NO_INVOKER_MESSAGE = "this view has no endpoint invoker: build it with the app's request, or pass invoker: in a test"
    IN_MOUNT_MESSAGE = "call_endpoint inside mount: return the data from the page's endpoint"

    # An endpoint of the view failed: the status and the messages of the Boto::Error it answered.
    class EndpointError < StandardError
      attr_reader :status, :messages

      def initialize(status, messages)
        @status = status
        @messages = messages
        super(messages.join(", "))
      end
    end

    # A view reached past its endpoint, into an operation, a repository or a model (raised in development and test).
    class LayerError < StandardError; end

    class << self
      # The Boto::Endpoint this view mirrors, set once at boot by the web's registry.
      attr_accessor :endpoint

      # Symbol name of the layout in _layouts/, or false for a view without one. Inherited by subclasses.
      def layout(name = nil)
        return declare_layout(name) unless name.nil?
        return @layout if defined?(@layout)

        superclass.respond_to?(:layout) ? superclass.layout : DEFAULT_LAYOUT
      end

      # The view of one endpoint return: mount takes it, and the invoker runs the endpoints the view calls.
      def build(value, invoker: nil)
        view = new(NO_INPUTS, {}, invoker:)
        view.load(value)
        view.clear_changes!
        view
      end

      private

      def declare_layout(name)
        raise ArgumentError, LAYOUT_MESSAGE unless name == false || name.is_a?(Symbol)

        @layout = name
      end
    end

    def initialize(inputs, states = {}, invoker: nil)
      super(inputs, states)
      @invoker = invoker
      @loading = false
    end

    # The default view has nothing to read from the endpoint's return.
    def mount(_value) = nil

    # Runs mount with the endpoint's return. The endpoint calls are refused while it runs (see call_endpoint).
    def load(value)
      @loading = true
      mount(value)
    ensure
      @loading = false
    end

    # Runs one of the app's endpoints and answers its serialized return.
    def call_endpoint(klass, **params)
      refuse_in_mount!
      invoke(klass, **params)
    end

    # Runs the view's endpoint again and mounts its new return.
    def reload
      refuse_in_mount!
      load(invoke(self.class.endpoint))
    end

    private

    def refuse_in_mount!
      raise ArgumentError, IN_MOUNT_MESSAGE if @loading
    end

    def invoke(klass, **params)
      raise ArgumentError, NO_INVOKER_MESSAGE unless @invoker

      @invoker.call(klass, **params)
    rescue Boto::Error => error
      raise EndpointError.new(error.status, messages_of(error))
    end

    # A 422 carries one message per invalid param; any other error has its detail, or its status title.
    def messages_of(error)
      return [error.message] unless error.errors&.any?

      error.errors.map { _1[:message] }
    end
  end
end
