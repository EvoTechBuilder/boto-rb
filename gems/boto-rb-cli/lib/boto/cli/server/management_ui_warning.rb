# frozen_string_literal: true

require "stringio"

module Boto
  module CLI
    class Server
      # Warns before a development run boots when its telemetry has no management UI to send to.
      class ManagementUiWarning
        def initialize(root:, err:)
          @root = root
          @err = err
        end

        def call(plan, env_name:)
          boot = Boto::Boot.new(plan, root: @root, warn_output: StringIO.new)
          configuration_for = ->(name) { boot.configuration(name, env_name: env_name) }
          companions = Companion.all.map(&:name)
          Warnings::TelemetryManagementUi.new(plan: plan, companions: companions, configuration_for: configuration_for)
                                         .warnings.each { @err.puts _1 }
        end
      end
    end
  end
end
