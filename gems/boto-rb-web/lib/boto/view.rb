# frozen_string_literal: true

module Boto
  # The view of an endpoint (proposal 0058): a component that shows what the endpoint returns. It has no route. The
  # endpoint it mirrors runs with its plugins, auth and params, and the web renders the view from that return. Its
  # params are its inputs: a reload runs the endpoint again with them.
  class View < Component
    DEFAULT_LAYOUT = :application
    LAYOUT_MESSAGE = "layout must be a Symbol or false"
    NO_INPUTS = {}.freeze
    NO_INVOKER_MESSAGE = "this view has no endpoint invoker: build it with the app's request, or pass invoker: in a test"
    PARAM_CLASH_MESSAGE = "%<view>s: the endpoint param %<name>s clashes with a method of the view; rename the param"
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
      attr_reader :endpoint

      # Its params are the view's inputs, so each one gets a reader, as an input does. A boot that names the view again
      # keeps the reader it has.
      def endpoint=(klass)
        @endpoint = klass
        klass.params.names.each { |name| define_param_reader(name) }
      end

      # The params of the mirrored endpoint: read from the request, kept in the snapshot and read again on a reload.
      def params = endpoint.params

      # Symbol name of the layout in _layouts/, or false for a view without one. Inherited by subclasses.
      def layout(name = nil)
        return declare_layout(name) unless name.nil?
        return @layout if defined?(@layout)

        superclass.respond_to?(:layout) ? superclass.layout : DEFAULT_LAYOUT
      end

      # The view of one endpoint return: mount takes it, and the invoker runs the endpoints the view calls. The params
      # are the ones the endpoint ran with (see PageResponder).
      def build(value, invoker: nil, params: NO_INPUTS)
        view = new(params, {}, invoker:)
        view.load(value)
        view.clear_changes!
        view
      end

      # The view with its params coerced and no mount: what reads its channels without loading its data.
      def instance_for(**attrs) = new(params.call(path: attrs, query: NO_INPUTS, body: NO_INPUTS), {})

      private

      # A param gets a reader like an input; a name the view already answers (mount, reload, a state) would be
      # shadowed, so it stops the boot. A second boot (reload in development) finds its own readers and keeps them.
      def define_param_reader(name)
        return if param_readers.include?(name)
        raise ArgumentError, format(PARAM_CLASH_MESSAGE, view: self.name, name:) if method_defined?(name) ||
                                                                                   private_method_defined?(name)

        define_method(name) { @inputs[name] }
        param_readers << name
      end

      def param_readers = @param_readers ||= []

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

    # The invoker of the request that runs the view's action: the view never holds the env.
    def attach_invoker(invoker)
      @invoker = invoker
      self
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

    # Runs the view's endpoint again, with the params it has, and mounts its new return. A browser's refresh does it.
    def reload
      refuse_in_mount!
      load(invoke(self.class.endpoint, **@inputs))
    end

    def refresh = reload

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
