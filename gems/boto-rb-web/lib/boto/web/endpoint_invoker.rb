# frozen_string_literal: true

module Boto
  module Web
    # How a view runs the app's endpoints: in this process, with the request's env (Builder#invoke). One per request;
    # the env stays here, never in the view.
    class EndpointInvoker
      def initialize(builder, env)
        @builder = builder
        @env = env
      end

      def call(klass, **params) = @builder.invoke(klass, @env, **params)
    end
  end
end
