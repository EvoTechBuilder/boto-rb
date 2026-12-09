# frozen_string_literal: true

module Boto
  module Web
    # How a view runs the app's endpoints: in this process, with the request's env (Builder#invoke). One per request;
    # the env stays here, never in the view. It also hands the view the request's browser (see Browser). The browser
    # is built on its first read, so a view that never reads it allocates nothing for it.
    class EndpointInvoker
      def initialize(builder, env, envelope: nil)
        @builder = builder
        @env = env
        @envelope = envelope
      end

      def call(klass, **params) = @builder.invoke(klass, @env, **params)

      # The request's browser: the envelope's for an action, the request's for a view's GET.
      def browser = @browser ||= @envelope ? Browser.for_envelope(@envelope, @env) : Browser.for_page(@env)

      # The commands the action queued on the browser; none when the view never read it.
      def commands = @browser ? @browser.commands : Browser::NO_QUEUED

      # The request's cookies for the view or component this invoker serves (see RequestCookies).
      def cookies = @cookies ||= RequestCookies.new(@env)
    end
  end
end
