# frozen_string_literal: true

module Boto
  # Base of the stateful components: the subclass declares its selector, inputs, states and actions.
  class Component
    extend Arguments

    NO_INVOKER_MESSAGE = "no endpoint invoker: build it with the app's request, or pass invoker: in a test"

    class << self
      def definition = @definition ||= Definition.new

      def selector(name)
        definition.selector = name
      end

      # default: is the value of a prop the tag does not pass.
      def prop(name, type, required: false, default: nil, **constraints)
        definition.add_input(Definition::Input.build(name:, type: Boto::Types.build(type, **constraints),
                                                     declared_type: type, required:, default:))
        define_method(name) { @inputs[name] }
      end

      # The old name of prop: it still works, and the boot warns about the declaration (Boto::Web::DeprecatedInputs).
      def input(name, type, **)
        location = caller_locations(1, 1).first
        prop(name, type, **)
        definition.add_deprecated_input(name, location.path, location.lineno)
      end

      def state(name, declared_type, default: nil, required: true, readonly: false, store: nil, cookie: nil,
                **constraints)
        type = Boto::Types.build(declared_type, **constraints)
        declare_state(name, type:, declared_type:, default:, required:, readonly:, store:, cookie:)
      end

      # The state a tag binds with [(model)]: a parent's state flows in and out of it. One per component.
      def model(name, type, **constraints)
        raise ArgumentError, "#{self.name} declares its model twice" if definition.model_name

        state(name, type, required: false, **constraints)
        definition.model_name = name
      end

      def computed(name) = definition.add_computed(name)

      # The declared types of the params a view reads like inputs; a component has none.
      def declared_params = {}

      def action(name) = definition.add_action(name, check_action_arguments!(name), event: event_parameter?(name))

      def action?(name) = definition.action?(name)

      def subscribe(&block)
        definition.channels_block = block
      end

      # The endpoint the mount takes its data from: its return is the mount's argument (see Component::Source).
      def source(endpoint, **mapping)
        raise ArgumentError, "#{name} declares its source twice" if definition.source

        definition.source = Source.new(endpoint:, mapping: mapping.freeze)
      end

      # The HTML of the instance's template, as the page renders it: for tests, with no app or server.
      def render(instance) = Boto::Web::TemplatePreview.render(instance)

      # invoker: the request's endpoint invoker, needed only by a component with a source.
      def build(invoker: nil, **attrs)
        check_known_attributes!(attrs)
        inputs = coerce_inputs(attrs.slice(*definition.input_names))
        instance = new(inputs, attrs.slice(*definition.state_names), invoker:)
        instance.run_mount
        instance.clear_changes!
        instance
      end

      private

      # A state whose type is already built: `state` builds it from the declared type, a form from its field's.
      def declare_state(name, type:, declared_type:, default: nil, required: true, readonly: false, store: nil,
                        cookie: nil)
        Store.check!(name, store, declared_type)
        Store.check_cookie!(name, store, cookie)
        cookie_name = Store.cookie_name_for(self.name, name, cookie) if store == :cookie
        definition.add_state(Definition::State.new(name:, type:, declared_type:, default:, required:, readonly:,
                                                   store:, cookie_name:))
        define_method(name) { @values[name] }
        define_method("#{name}=") { |value| write_state(name, value) }
      end

      def check_known_attributes!(attrs)
        unknown = attrs.keys - definition.input_names - definition.state_names
        raise ArgumentError, "unknown attributes: #{unknown.join(', ')}" if unknown.any?
      end

      def coerce_inputs(given)
        definition.inputs.values.to_h do |input|
          next [input.name, input.coerce(given[input.name])] if given.key?(input.name)
          raise ArgumentError, "missing prop: #{input.name}" if input.required

          [input.name, input.default]
        end
      end
    end

    def initialize(inputs, states = {}, invoker: nil)
      @inputs = inputs.freeze
      @invoker = invoker
      @values = {}
      @changed = {}
      @events = []
      self.class.definition.states.each_value { |state| @values[state.name] = state.default_value }
      states.each { |name, value| set_value(self.class.definition.states.fetch(name), value) }
      restore_cookie_states
    end

    attr_reader :events, :invoker

    # The invoker of the request this instance renders in: only a source runs an endpoint with it.
    def attach_invoker(invoker)
      @invoker = invoker
      self
    end

    def mount; end

    def refresh = run_mount

    # The mount of a build or a refresh: a component with a source mounts its endpoint's return, the others nothing.
    def run_mount
      source = self.class.definition.source
      source ? mount(source.fetch(@invoker, @inputs)) : mount
    end

    def pending?(_name) = false

    # Runs one of the app's endpoints in process (its auth, authorize and params) and answers its serialized return. A
    # Boto::Error of the endpoint becomes a Boto::View::EndpointError with its status and messages.
    def call_endpoint(klass, **params) = invoke(klass, **params)

    def emit(name, **data)
      @events << { name:, data: }
    end

    def changed_states = @changed.keys

    def clear_changes!
      @changed.clear
    end

    def channels
      block = self.class.definition.channels_block
      block ? Array(instance_exec(&block)) : []
    end

    private

    def invoke(klass, **params)
      raise ArgumentError, NO_INVOKER_MESSAGE unless @invoker

      @invoker.call(klass, **params)
    rescue Boto::Error => e
      raise Boto::View::EndpointError.new(e.status, messages_of(e), errors_by_param(e))
    end

    # A 422 carries one message per invalid param; any other error has its detail, or its status title.
    def messages_of(error)
      return [error.message] unless error.errors&.any?

      error.errors.map { it[:message] }
    end

    def errors_by_param(error)
      return Boto::View::EndpointError::NO_ERRORS unless error.errors&.any?

      error.errors.each_with_object({}) do |entry, by_param|
        (by_param[entry[:param]] ||= []) << entry[:message] if entry[:param]
      end
    end

    # The request's cookies (see RequestCookies): the empty ones when the instance was built with no request.
    def cookies = @invoker ? @invoker.cookies : Boto::Web::RequestCookies::NONE

    # The browser of the request (see Web::Browser): a view's mount only reads it, an action may also run its commands.
    def browser = @invoker ? @invoker.browser : Boto::Web::Browser::NONE

    def set_cookie(name, value, **) = cookies.set(name, value, **)

    def delete_cookie(name, **) = cookies.delete(name, **)

    def write_state(name, value)
      state = self.class.definition.states.fetch(name)
      set_value(state, value)
      persist_cookie(state)
    end

    def set_value(state, value)
      @values[state.name] = state.coerce(value)
      @changed[state.name] = true
    end

    # A cookie store is read on every request of the instance, so the browser's last write (the snapshot) and the
    # cookie agree; a cookie that does not convert gives the default.
    def restore_cookie_states
      self.class.definition.states.each_value do |state|
        next unless state.store == :cookie

        raw = cookies[state.cookie_name]
        @values[state.name] = Store.from_cookie(state, raw) unless raw.nil?
      end
    end

    # Only a request can hold the cookie: a change made with no request stays in the instance.
    def persist_cookie(state)
      return unless state.store == :cookie && @invoker

      value = @values[state.name]
      value.nil? ? cookies.delete(state.cookie_name) : cookies.set(state.cookie_name, value.to_s, **Store::COOKIE_OPTIONS)
    end
  end
end
