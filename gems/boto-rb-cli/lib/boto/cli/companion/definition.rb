# frozen_string_literal: true

module Boto
  module CLI
    module Companion
      # A validated companion: env names the variable that fixes its port, default is used when it is unset.
      Definition = Data.define(:name, :env, :default, :app_block)
    end
  end
end
