# frozen_string_literal: true

module Boto
  # What `<Project>.app` returns: the project name, the environment it booted with, its own Boto::Env, the
  # plugin instances declared for it, the SSE settings (queue size of each subscription) and its credentials.
  ProjectContext = Data.define(:name, :env_name, :env, :plugins, :streams, :credentials) do
    def initialize(name:, env_name:, env:, plugins: [], streams: Configuration::Streams::DEFAULTS,
                   credentials: Credentials.empty(project: name))
      super(name: name, env_name: env_name, env: env, plugins: plugins.dup.freeze, streams: streams,
            credentials: credentials)
    end

    def plugin(name)
      plugins.find { |plugin| plugin.class.plugin_name == name.to_sym }
    end
  end
end
