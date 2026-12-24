# frozen_string_literal: true

module Boto
  class Component
    # What one component class declares. Names are unique across inputs, states, computeds and actions.
    class Definition
      # Coercion of a state value; a schema instance (or a list of them) is kept as it is.
      State = Data.define(:name, :type, :declared_type, :default, :required, :readonly, :store, :cookie_name) do
        def coerce(value)
          return value if value.nil? && !required
          return value if already_typed?(value)

          type.coerce(value)
        end

        # The default is copied per instance, so a mutable default ([]) is never shared.
        def default_value
          return nil if default.nil?

          coerce(default.dup)
        end

        private

        def already_typed?(value) = Definition.schema_typed?(declared_type, value)
      end

      # An input is optional by default: a missing optional input is nil. Like a state, it keeps the
      # schema instances a parent passes from its own state.
      # The default is coerced once, when the class loads, and frozen: every instance shares it.
      Input = Data.define(:name, :type, :declared_type, :required, :default) do
        def self.build(default: nil, **)
          input = new(default: nil, **)
          default.nil? ? input : input.with(default: input.coerce(default).freeze)
        end

        def coerce(value)
          return nil if value.nil? && !required
          return value if Definition.schema_typed?(declared_type, value)

          type.coerce(value)
        end
      end

      # A value already of the declared schema (or a list of it) needs no coercion.
      def self.schema_typed?(declared_type, value)
        item = declared_type.is_a?(Array) ? declared_type.first : declared_type
        return false unless Boto::Types::SchemaRef.schema?(item)
        return value.is_a?(Array) && value.all?(item) if declared_type.is_a?(Array)

        value.is_a?(item)
      end

      # The type of one keyword of an action, declared by `arg` right above the `action def`.
      Arg = Data.define(:name, :type, :declared_type)

      attr_accessor :selector, :channels_block, :source, :model_name

      # A declaration made with the old `input` name, in the order of the class body.
      DeprecatedInput = Data.define(:name, :path, :line)

      attr_reader :inputs, :states, :forms, :computeds, :actions, :pending_args, :deprecated_inputs

      def initialize
        @deprecated_inputs = []
        @inputs = {}
        @states = {}
        @forms = {}
        @computeds = []
        @actions = []
        @action_args = {}
        @event_actions = []
        @pending_args = {}
        @names = []
      end

      def add_input(input)
        ensure_no_pending_args!
        register(input.name) { @inputs[input.name] = input }
      end

      def add_deprecated_input(name, path, line)
        @deprecated_inputs << DeprecatedInput.new(name:, path:, line:)
      end

      def add_state(state)
        ensure_no_pending_args!
        register(state.name) { @states[state.name] = state }
      end

      def add_form(form)
        ensure_no_pending_args!
        register(form.name) { @forms[form.name] = form }
      end

      def add_computed(name)
        ensure_no_pending_args!
        register(name) { @computeds << name }
      end

      # The args collected since the last action become this action's keywords.
      def add_action(name, args, event: false)
        register(name) do
          @actions << name
          @action_args[name] = args
          @event_actions << name if event
          @pending_args = {}
        end
      end

      def add_arg(arg)
        raise ArgumentError, "arg #{arg.name} is declared twice before the same action" if @pending_args.key?(arg.name)

        @pending_args[arg.name] = arg
      end

      def action?(name) = @actions.include?(name)

      def action_args(name) = @action_args.fetch(name)

      # An action declared `action def name(event)` gets the DOM event that fired it (see View::Event).
      def action_event?(name) = @event_actions.include?(name)

      def input_names = @inputs.keys

      def state_names = @states.keys

      private

      def register(name)
        raise ArgumentError, "#{name} is already declared in this component" if @names.include?(name)

        @names << name
        yield
      end

      def ensure_no_pending_args!
        return if @pending_args.empty?

        names = @pending_args.keys.map { |name| ":#{name}" }.join(", ")
        raise ArgumentError, "arg #{names} has no action def after it"
      end
    end
  end
end
