# frozen_string_literal: true

module Boto
  module CLI
    module Companion
      # What a companion app receives from the run: apps and ports by project name, gateways with their refs.
      # frontends: name => Configuration of each spa served by Vite that has config/plugins.rb (it has no Boto::App).
      Context = Data.define(:solution, :apps, :frontends, :ports, :gateways, :env_name, :host)
    end
  end
end
