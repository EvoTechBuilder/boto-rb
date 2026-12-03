# frozen_string_literal: true

module Boto
  class App
    # check! runs before every call: the limiter first, so a call that authorize denies still counts,
    # then the authorize block with the keywords it declared.
    Guard = Data.define(:limiter, :key_reader, :block, :keys) do
      def check!(env, args)
        limiter.check!(key_reader.call(args)) if limiter
        authorize!(env, args) if block
      end

      private

      def authorize!(env, args)
        principal = env[Endpoint::PRINCIPAL_KEY]
        raise Boto::Error::Unauthorized.new unless principal
        raise Boto::Error::Forbidden.new unless block.call(principal, **keyword_args(args))
      end

      def keyword_args(args)
        keys == Endpoint::ALL_KEYWORDS ? args : args.slice(*keys)
      end
    end
  end
end
