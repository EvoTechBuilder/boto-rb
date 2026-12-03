# frozen_string_literal: true

module Boto
  # What `<Project>.app` returns: the project name, the environment it booted with, its own Boto::Env and the
  # plugin instances declared for it.
  ProjectContext = Data.define(:name, :env_name, :env, :plugins) do
    def initialize(name:, env_name:, env:, plugins: [])
      super(name: name, env_name: env_name, env: env, plugins: plugins.dup.freeze)
    end

    def plugin(name)
      plugins.find { |plugin| plugin.class.plugin_name == name.to_sym }
    end
  end
end
