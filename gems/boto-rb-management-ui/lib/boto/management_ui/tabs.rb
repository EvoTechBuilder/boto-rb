# frozen_string_literal: true

module Boto
  module ManagementUi
    # The rule "abas só do que existe": a tab or subtab shows only when the run has what it shows.
    # The subtab ids are the ones the monitor script draws (assets/monitor/constants.js).
    module Tabs
      SERVICES = "services"
      GATEWAY = "gateway"
      MONITOR = "monitor"
      LABELS = { SERVICES => "Serviços", GATEWAY => "Gateway", MONITOR => "Monitor" }.freeze

      TELEMETRY_SUBTABS = %w[routes errors traces runtime].freeze
      N_PLUS_ONE = "n_plus_one"
      STREAMS = "streams"
      JOBS = "jobs"
      SPA_SUBTABS = %w[pages js_errors apis traces runtime].freeze

      module_function

      def main(context)
        tabs = [SERVICES]
        tabs << GATEWAY if context.gateways.any?
        tabs << MONITOR if context.apps.merge(context.frontends).each_value.any? { |app| AppTraits.telemetry?(app) }
        tabs
      end

      # The tab the panel opens on: the monitor when the run has one, as it always was; else the services.
      def default_main(main_tabs) = main_tabs.include?(MONITOR) ? MONITOR : SERVICES

      def service(app)
        return SPA_SUBTABS if AppTraits.spa?(app)

        tabs = AppTraits.telemetry?(app) ? TELEMETRY_SUBTABS.dup : []
        tabs << N_PLUS_ONE if AppTraits.telemetry?(app) && AppTraits.database?(app)
        tabs << STREAMS if AppTraits.streams?(app)
        tabs << JOBS if AppTraits.jobs?(app)
        tabs
      end

      # A spa served by Vite has the browser subtabs only when its configuration takes browser telemetry.
      def frontend(configuration) = configuration && AppTraits.spa?(configuration) ? SPA_SUBTABS : []
    end
  end
end
