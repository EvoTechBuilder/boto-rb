# frozen_string_literal: true

require "json"

module Boto
  module ManagementUi
    # The browser side of each spa of the run that has :telemetry browser:. POST /spas/<name>/rum takes its beacons
    # (the spa's dev proxy sends them here, same origin); GET /spas/<name>/telemetry.json gives its browser config.
    class Spas
      PATH = %r{\A/spas/(?<name>[a-z][a-z0-9_]*)/(?<action>rum|telemetry\.json)\z}
      RUM_ACTION = "rum"
      ENDPOINT_KEY = "endpoint"
      CONFIG_METHODS = %w[GET HEAD].freeze
      JSON_TYPE = "application/json; charset=utf-8"
      TEXT_TYPE = "text/plain; charset=utf-8"
      NO_STORE = "no-store"

      Spa = Data.define(:browser, :config)

      # apps: name => Boto::App (or a frontend's Configuration, which has plugins too) of the run. Only those whose
      # telemetry takes browser beacons get a Spa.
      def initialize(apps:)
        @spas = apps.each_with_object({}) do |(name, app), spas|
          spas[name] = build_spa(name, app) if AppTraits.spa?(app)
        end.freeze
      end

      # nil when the path is not a spa's, so the caller falls through to the panel.
      def call(env)
        match = PATH.match(env["PATH_INFO"].to_s)
        return unless match

        spa = @spas[match[:name]]
        return text(404, "Not Found") unless spa
        return spa.browser.receiver.call(env) if match[:action] == RUM_ACTION

        config(env, spa)
      end

      def start = @spas.each_value { _1.browser.start }

      def stop = @spas.each_value { _1.browser.stop }

      # Hands the pending browser series to the delivery now, instead of at the next interval.
      def flush = @spas.each_value { _1.browser.flush }

      private

      def build_spa(name, app)
        telemetry = AppTraits.plugin(app, AppTraits::TELEMETRY)
        browser = BrowserTelemetry.new(name: name,
                                       operations_path: BrowserTelemetry.project_operations_path(telemetry.project_dir))
        Spa.new(browser: browser, config: config_json(name, telemetry))
      end

      # The plugin's own browser meta, with the endpoint of this origin: the beacons come through /spas/<name>/rum.
      def config_json(name, telemetry)
        meta = JSON.parse(telemetry.browser_meta(base: AppTraits::BROWSER_BASE))
        JSON.generate(meta.merge(ENDPOINT_KEY => "/spas/#{name}/#{RUM_ACTION}")).freeze
      end

      def config(env, spa)
        return text(405, "Method Not Allowed") unless CONFIG_METHODS.include?(env["REQUEST_METHOD"])

        [200, { "content-type" => JSON_TYPE, "cache-control" => NO_STORE }, [spa.config]]
      end

      def text(status, body)
        [status, { "content-type" => TEXT_TYPE }, [body]]
      end
    end
  end
end
