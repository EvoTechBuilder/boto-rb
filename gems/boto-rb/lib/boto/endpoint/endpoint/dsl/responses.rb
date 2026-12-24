# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Output declarations: the status, the return schema, the summary and the error statuses.
      module Responses
        def status(code)
          raise ArgumentError, "invalid status #{code.inspect}" unless valid_status?(code)
          raise ArgumentError, EVENTS_CONFLICT_MESSAGE if events?
          raise ArgumentError, SOCKET_CONFLICT_MESSAGE if socket?

          @status = code
        end

        def default_status
          @status || DEFAULT_STATUS
        end

        def returns(schema)
          raise ArgumentError, "returns already declared" if @return_schema
          raise ArgumentError, EVENTS_CONFLICT_MESSAGE if events?
          raise ArgumentError, SOCKET_CONFLICT_MESSAGE if socket?

          @return_schema = single_return_schema(schema)
          @returns_list = schema.is_a?(Array)
        end

        attr_reader :return_schema, :summary_text

        # Declares that a call may answer with a redirect (redirect_to); it is what the boot-time checks read.
        def redirects
          raise ArgumentError, REDIRECTS_CONFLICT_MESSAGE if events?
          raise ArgumentError, SOCKET_CONFLICT_MESSAGE if socket?

          @redirects = true
        end

        def redirects? = @redirects == true

        def returns_list?
          @returns_list == true
        end

        def summary(text)
          raise ArgumentError, SUMMARY_MESSAGE unless text.is_a?(String) && !text.strip.empty?

          @summary_text = text.dup.freeze
        end

        def errors(*statuses)
          statuses.each do |status|
            raise ArgumentError, "invalid error status #{status.inspect}" unless valid_error_status?(status)
          end
          @error_statuses = (error_statuses + statuses).uniq.sort.freeze
        end

        def error_statuses
          @error_statuses || NO_ERROR_STATUSES
        end

        private

        def valid_status?(code)
          code.is_a?(Integer) && STATUS_RANGE.cover?(code)
        end

        def single_return_schema(schema)
          candidate = schema.is_a?(Array) && schema.size == 1 ? schema.first : schema
          raise ArgumentError, RETURNS_MESSAGE unless schema_class?(candidate)

          candidate
        end

        def valid_error_status?(code)
          code.is_a?(Integer) && ERROR_STATUS_RANGE.cover?(code)
        end
      end
    end
  end
end
