# frozen_string_literal: true

module Boto
  class Endpoint
    module Dsl
      # Middlewares declared on one endpoint, run after its plugins (see Boto::Middleware).
      module Middlewares
        def middleware(klass, **options)
          ensure_middleware_class!(klass)
          ensure_middleware_not_declared!(klass)

          @middlewares = (middlewares + [[klass, options.freeze]]).freeze
        end

        def middlewares
          @middlewares || NO_MIDDLEWARES
        end

        private

        def ensure_middleware_class!(klass)
          return if klass.is_a?(Class) && klass < Boto::Middleware

          raise ArgumentError, format(MIDDLEWARE_MESSAGE, klass: klass.inspect)
        end

        def ensure_middleware_not_declared!(klass)
          return unless middlewares.any? { |declared, _options| declared == klass }

          raise ArgumentError, format(MIDDLEWARE_DUPLICATE_MESSAGE, klass: klass.inspect)
        end
      end
    end
  end
end
