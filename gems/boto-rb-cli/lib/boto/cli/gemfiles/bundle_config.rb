# frozen_string_literal: true

require "fileutils"

module Boto
  module CLI
    module Gemfiles
      # The .bundle/config of a reduced solution: deployment mode, and the groups left out of the install.
      class BundleConfig
        PATH = File.join(".bundle", "config")
        SEPARATOR = ":"
        TEMPLATE = <<~YAML
          ---
          BUNDLE_DEPLOYMENT: "true"
          BUNDLE_WITHOUT: "%<without>s"
        YAML

        def initialize(without:)
          @without = without
        end

        def write(dir)
          path = File.join(dir, PATH)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, render)
        end

        def render = format(TEMPLATE, without: @without.join(SEPARATOR))
      end
    end
  end
end
