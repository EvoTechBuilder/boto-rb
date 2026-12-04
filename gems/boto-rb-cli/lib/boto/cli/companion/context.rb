# frozen_string_literal: true

module Boto
  module CLI
    module Companion
      # What a companion app receives from the run: apps and ports by project name, gateways with their refs.
      Context = Data.define(:solution, :apps, :ports, :gateways, :env_name, :host)
    end
  end
end
