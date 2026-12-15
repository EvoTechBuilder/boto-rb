# frozen_string_literal: true

module Boto
  class Component
    # The `arg` declarations: each one types a keyword of the `action def` right below it. An action may also take the
    # DOM event that fired it, as its only positional parameter (`action def choose(event)`).
    module Arguments
      KEYWORD_KINDS = %i[keyreq key].freeze
      REST_KIND = :keyrest
      POSITIONAL_KINDS = %i[req opt].freeze
      EVENT_PARAMETER = %i[req event].freeze

      def arg(name, type, **constraints)
        definition.add_arg(Definition::Arg.new(name:, type: Boto::Types.build(type, **constraints),
                                               declared_type: type))
      end

      # Coerces the keywords of an action from untrusted input; collects the errors of every arg.
      def coerce_args(action_name, given)
        raise ArgumentError, "#{action_name} is not an action of #{name}" unless definition.action?(action_name)

        coerced = {}
        errors = []
        definition.action_args(action_name).each_value do |arg|
          coerced[arg.name] = arg.type.coerce(given[arg.name])
        rescue Boto::Types::Invalid => e
          errors.concat(e.errors.map do |error|
            { path: Boto::Types.join_path(arg.name.to_s, error[:path]), message: error[:message] }
          end)
        end
        raise Boto::Types::Invalid, errors if errors.any?

        coerced
      end

      private

      # Returns the pending args once they match the keywords of the action; raises otherwise.
      def check_action_arguments!(action_name)
        keywords = action_keyword_names(action_name)
        pending = definition.pending_args
        missing = keywords - pending.keys
        raise ArgumentError, "#{action_name} has keywords without arg: #{list(missing)}" if missing.any?

        extra = pending.keys - keywords
        raise ArgumentError, "arg without keyword in #{action_name}: #{list(extra)}" if extra.any?

        check_positional!(action_name)
        pending
      end

      def check_positional!(action_name)
        positional = action_parameters(action_name).select { |kind, _| POSITIONAL_KINDS.include?(kind) }
        return if positional.empty? || positional == [EVENT_PARAMETER]

        raise ArgumentError, "#{action_name} takes only the event as a positional parameter: (event)"
      end

      def event_parameter?(action_name) = action_parameters(action_name).include?(EVENT_PARAMETER)

      # An action with no method yet has no keywords; the name check of the definition reports that case.
      def action_keyword_names(action_name)
        parameters = action_parameters(action_name)
        if parameters.any? do |kind, _|
          kind == REST_KIND
        end
          raise ArgumentError,
                "#{action_name} cannot take **rest: declare each keyword with arg"
        end

        parameters.filter_map { |kind, keyword| keyword if KEYWORD_KINDS.include?(kind) }
      end

      def action_parameters(action_name)
        return [] unless method_defined?(action_name) || private_method_defined?(action_name)

        instance_method(action_name).parameters
      end

      def list(names) = names.map { |name| ":#{name}" }.join(", ")
    end
  end
end
