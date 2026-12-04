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
      SPA_SUBTABS = %w[pages js_errors apis traces runtime].freeze

      module_function

      # Without a context (the gateway's own panel) the tabs are Serviços and Monitor, as they always were.
      def main(context = nil)
        return [SERVICES, MONITOR] unless context

        tabs = [SERVICES]
        tabs << GATEWAY if context.gateways.any?
        tabs << MONITOR if context.apps.each_value.any? { |app| AppTraits.telemetry?(app) }
        tabs
      end

      # The tab the panel opens on: the monitor when the run has one, as it always was; else the services.
      def default_main(main_tabs) = main_tabs.include?(MONITOR) ? MONITOR : SERVICES

      def service(app)
        return SPA_SUBTABS if AppTraits.spa?(app)

        tabs = AppTraits.telemetry?(app) ? TELEMETRY_SUBTABS.dup : []
        tabs << N_PLUS_ONE if AppTraits.database?(app)
        tabs << STREAMS if AppTraits.streams?(app)
        tabs
      end
    end
  end
end
