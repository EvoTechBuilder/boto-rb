# frozen_string_literal: true

require "pathname"

module Boto
  class Boot
    # The Boto::Env of a project for one boot: solution files, project files, the process and the port of the run.
    class EnvSources
      def initialize(root:, env:, process_env:, ports:)
        @root = root
        @env = env
        @process_env = process_env
        @ports = ports
      end

      # Precedence is port > process > project > solution. The process snapshot is taken before solution
      # values reach ENV.
      def project_env(name, project_dir, env_name)
        load_solution_env(env_name)
        project_values, project_paths = Env::Files.read_with_origin(project_dir, env_name: env_name)
        port = port_layer(name)
        Env.new(port, @process_env, project_values, @solution_env,
                sources: sources_for(port, project_values, project_paths),
                file_keys: @solution_paths.keys | project_paths.keys | port.keys)
      end

      private

      def port_layer(name)
        port = @ports[name]
        return NO_LAYER unless port

        { PORT_KEY => port.to_s }
      end

      # Later merges win: solution files, then project files, then the process, then the port layer on top.
      def sources_for(port, project_values, project_paths)
        sources = @solution_paths.transform_values { relative_path(_1) }
        sources.merge!(project_paths.transform_values { relative_path(_1) })
        sources.merge!(@process_env.keys.to_h { [_1, Env::PROCESS_SOURCE] })
        sources[PORT_KEY] = port_source(port, project_values, project_paths) if port.key?(PORT_KEY)
        sources
      end

      # A file that already declares this exact port stays the origin; any other port was chosen by the run.
      def port_source(port, project_values, project_paths)
        return RUN_SOURCE unless project_values[PORT_KEY] == port[PORT_KEY]

        relative_path(project_paths[PORT_KEY])
      end

      def relative_path(path)
        Pathname.new(path).relative_path_from(Pathname.new(File.expand_path(@root))).to_s
      end

      # Solution values reach @env (ENV by default) for gems that read it directly, without overwriting it.
      def load_solution_env(env_name)
        return if @solution_env

        @process_env ||= @env.to_h.dup.freeze
        @solution_env, @solution_paths = Env::Files.read_with_origin(@root, env_name: env_name)
        @solution_env.each { |key, value| @env[key] = value unless @env.key?(key) }
      end
    end
  end
end
