# frozen_string_literal: true

module Boto
  # The view of an endpoint (proposal 0058): a component that shows what the endpoint returns. It has no route. The
  # endpoint it mirrors runs with its plugins, auth and params, and the web renders the view from that return. Its
  # params are its inputs: a reload runs the endpoint again with them.
  class View < Component
    include FormSubmission

    DEFAULT_LAYOUT = :application
    LAYOUT_MESSAGE = "layout must be a Symbol or false"
    NO_INPUTS = {}.freeze
    PARAM_CLASH_MESSAGE = "%<view>s: the endpoint param %<name>s clashes with a method of the view; rename the param"
    IN_MOUNT_MESSAGE = "call_endpoint inside mount: return the data from the view's endpoint"

    # An endpoint of the view failed: the status and the messages of the Boto::Error it answered. errors: the
    # messages of a 422 by param ("name", "items[0].quantity"); an error with no param stays only in messages.
    class EndpointError < StandardError
      NO_ERRORS = {}.freeze

      attr_reader :status, :messages, :errors

      def initialize(status, messages, errors = NO_ERRORS)
        @status = status
        @messages = messages
        @errors = errors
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

      # The view's params are the endpoint's, so the templates compile against the types the endpoint declares.
      def declared_params = endpoint.declared_param_types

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

      # A state per scalar field of the endpoint's body, a <field>_error for each and <name>_errors for the rest.
      def form(name, endpoint, store: nil)
        built = Form.new(name:, endpoint:)
        definition.add_form(built)
        built.fields.each do |field|
          declare_state(field.name, type: field.type, declared_type: field.declared_type, required: false, store:)
          state(built.field_error_state(field), String, required: false)
        end
        state(built.errors_state, [String], default: [])
      end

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
      # The explicit form saves one allocation per view: a bare super rebuilds the keyword hash.
      super(inputs, states, invoker:) # rubocop:disable Style/SuperArguments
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

    # As a component's, refused in mount: the view's data comes from its own endpoint.
    def call_endpoint(klass, **params)
      refuse_in_mount!
      super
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
  end
end
