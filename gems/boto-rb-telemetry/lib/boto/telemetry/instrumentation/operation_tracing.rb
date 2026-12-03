# frozen_string_literal: true

module Boto
  module Telemetry
    module Instrumentation
      # Times each Boto::Operation.call: the duration and the outcome go to the agent of the operation's project, and an
      # "operation" span goes to the trace of the running request. Operations are called with `.call` on the class, so
      # this module is prepended to the singleton class of Boto::Operation.
      module OperationTracing
        SUCCESS = "success"
        FAILURE = "failure"
        ERROR = "error"
        KIND = "operation"
        ANONYMOUS_NAME = "Boto::Operation"
        LOCK = Thread::Mutex.new

        # Agents by project name, replaced on each change so a call reads it without a lock.
        @agents = {}.freeze

        class << self
          # Idempotent: the plugin calls it on every start, and the prepend happens once per process.
          def install
            singleton = Boto::Operation.singleton_class
            singleton.prepend(self) unless singleton.include?(self)
          end

          def register(project, agent)
            LOCK.synchronize { @agents = @agents.merge(project => agent).freeze }
          end

          def unregister(project, agent)
            LOCK.synchronize { @agents = @agents.reject { |name, held| name == project && held.equal?(agent) }.freeze }
          end

          # The agent of the operation's own project: an operation of a project that runs elsewhere is not counted here.
          def trace(operation)
            agent = @agents[project_name(operation)]
            return yield unless agent

            measure(agent, operation) { yield }
          end

          private

          def measure(agent, operation)
            started = Tracing::Current::CLOCK.call
            outcome = ERROR
            result = yield
            outcome = result.success? ? SUCCESS : FAILURE
            result
          ensure
            finish(agent, operation, outcome, started)
          end

          def finish(agent, operation, outcome, started)
            finished = Tracing::Current::CLOCK.call
            name = operation.name || ANONYMOUS_NAME
            agent.record_operation(name, outcome, finished - started)
            Tracing::Current.trace&.add_span(KIND, name, started, finished)
          end

          # nil when the operation's namespace is not a booted project (for example, in a console without it).
          def project_name(operation)
            operation.project_app.name
          rescue Boto::ProjectApp::NotBootedError
            nil
          end
        end

        def call(...)
          OperationTracing.trace(self) { super }
        end
      end
    end
  end
end
