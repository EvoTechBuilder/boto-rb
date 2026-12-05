# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a state is sent to the browser in the snapshot, so a state named like a secret
      # (password, token...) leaks it. Only warns; the check still passes.
      class SecretState
        STATE_CALL = :state
        SECRET_NAME = /password|secret|token|api_key|apikey|credential/
        MESSAGE = "%<project>s: %<file>s:%<line>d declares the state :%<name>s, which looks like a secret; " \
                  "states go to the browser in the snapshot, so keep the secret on the server"

        def initialize(project:, source:)
          @project = project
          @source = source
        end

        def warnings = @source.ruby_files.flat_map { secret_states(_1) }

        private

        def secret_states(relative)
          ViewSource.calls(@source.parse(relative)).filter_map do |call|
            name = state_name(call)
            next unless name && SECRET_NAME.match?(name)

            format(MESSAGE, project: @project, file: @source.display(relative), name: name,
                            line: call.location.start_line)
          end
        end

        # The name of a `state :name, ...` call, or nil for any other call.
        def state_name(call)
          return unless call.receiver.nil? && call.name == STATE_CALL

          first = call.arguments&.arguments&.first
          first.unescaped if first.is_a?(Prism::SymbolNode)
        end
      end
    end
  end
end
