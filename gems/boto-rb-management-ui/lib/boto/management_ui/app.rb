# frozen_string_literal: true

require "monitor"

module Boto
  module ManagementUi
    # The management UI as a Rack app on its own port. `boto run` serves it beside the solution (a companion), and
    # `boto deploy` mounts it in production with no apps of its own, only the monitor. The ingest takes the agents'
    # batches with the monitor token; in production the rest sits behind Basic auth.
    class App
      INGEST_PATH = "/ingest"
      DEVELOPMENT_USER = "development"
      TEXT_TYPE = "text/plain; charset=utf-8"
      UNAUTHORIZED_BODY = "Unauthorized"
      THROTTLED_BODY = "Too Many Requests"

      # context: the run (its apps are the spas and the panel's services); setup: the environment, read at boot.
      def initialize(context, setup: Setup.new(env_name: context.env_name))
        setup.check!
        @setup = setup
        @lock = ::Monitor.new
        @auth = PasswordAuth.new(users: setup.users) if setup.production?
        @retention_days = setup.retention_days
        @spas = Spas.new(apps: context.apps.merge(context.frontends))
        @panel = Panel.new(context: context, env_name: context.env_name, base: "", retention: @retention_days,
                           monitor_api: -> { monitor_api })
        @job_requests = JobRequest.new(store: -> { store },
                                       guard: JobRequest::Guard.new(dev_host: context.host,
                                                                    restrict_hosts: !@setup.production?))
      end

      def call(env)
        return ingest.call(env) if env["PATH_INFO"] == INGEST_PATH
        return authenticate(env) unless @auth.nil?

        serve(env, DEVELOPMENT_USER)
      end

      # The store is opened on first use, so a run that serves no request never touches the database.
      def start
        start_in_process
        @spas.start
        start_retention if @setup.production?
      end

      def stop
        @retention&.stop
        @spas.stop
        Boto::Telemetry::Delivery::InProcess.unregister(@receiver) if @receiver
      end

      private

      # The panel's requests come before the spas and the panel; user is who asked, for the requests that change data.
      def serve(env, user) = @job_requests.call(env, user:) || @spas.call(env) || @panel.call(env)

      # PasswordAuth refuses a client with too many wrong passwords before the scrypt check runs again.
      def authenticate(env)
        principal = @auth.call(env)
        principal.nil? ? unauthorized : serve(env, principal[:user])
      rescue Boto::Error::TooManyRequests => e
        throttled(e.retry_after)
      end

      def throttled(retry_after)
        [429, { "content-type" => TEXT_TYPE, "retry-after" => retry_after.to_s }, [THROTTLED_BODY]]
      end

      def unauthorized
        [401, { "content-type" => TEXT_TYPE, "www-authenticate" => @auth.challenge }, [UNAUTHORIZED_BODY]]
      end

      def store = @lock.synchronize { @store ||= @setup.store }

      def ingest
        @lock.synchronize do
          @ingest ||= Monitor::Ingest.new(store: store, token: @setup.token, public: @setup.public_ingest?)
        end
      end

      def monitor_api
        @lock.synchronize do
          @monitor_api ||= Monitor::Api.new(queries: Monitor::Queries.new(store: store))
        end
      end

      # The agent hands batches over in this process when the telemetry gem is loaded; without it, nothing is sent.
      def start_in_process
        return unless defined?(Boto::Telemetry::Delivery::InProcess)

        @receiver = InProcessReceiver.new(store: store)
        Boto::Telemetry::Delivery::InProcess.register(@receiver)
      end

      def start_retention
        days = @retention_days
        @retention = Monitor::Retention.new(store: store, metrics_days: days[:metrics],
                                            traces_days: days[:traces]).start
      end
    end
  end
end
