# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Typed params declared on the class. Shared by endpoints and views; the body belongs to endpoints only.
      module Parameters
        def param(name, type, **options)
          params.declare(name, type, **options)
        end

        def params
          @params ||= Boto::Params.new
        end

        def declared_param_types = params.declared_types
      end
    end
  end
end
