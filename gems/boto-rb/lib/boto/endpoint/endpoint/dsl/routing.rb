# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # The route of an endpoint: one HTTP verb and one path, declared once per class.
      module Routing
        def get(path)
          define_route("GET", path)
        end

        def post(path)
          define_route("POST", path)
        end

        def put(path)
          define_route("PUT", path)
        end

        def patch(path)
          define_route("PATCH", path)
        end

        def delete(path)
          define_route("DELETE", path)
        end

        def query(path)
          define_route("QUERY", path)
        end

        def route
          @route
        end

        def path_param_names
          return [] unless route

          route.last.split("/").filter_map do |segment|
            segment.delete_prefix(DYNAMIC_PREFIX).to_sym if segment.start_with?(DYNAMIC_PREFIX)
          end
        end

        private

        def define_route(verb, path)
          raise RouteError, "route already defined: #{route.join(" ")}" if route
          unless path.is_a?(String) && path.start_with?("/")
            raise ArgumentError, "path must start with /: #{path.inspect}"
          end

          @route = [verb, path].freeze
        end
      end
    end
  end
end
