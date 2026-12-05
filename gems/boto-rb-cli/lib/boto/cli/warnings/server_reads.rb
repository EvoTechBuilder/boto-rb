# frozen_string_literal: true

require "boto/web"

module Boto
  module CLI
    module Warnings
      # Warning for `boto check`: a read the browser cannot run (outside the compiler's subset) makes the server render
      # its block on each change, so the file and line of each one are pointed out. Only warns; the check still passes.
      # registry: the project's components and views; helper_names: its client helpers, which a read may call.
      class ServerReads
        READ_MESSAGE = "%<project>s: %<file>s:%<line>d reads %<source>s on the server, so the browser asks the server " \
                       "to render its block; keep the read to the browser subset (states, inputs, client helpers)"
        BROKEN_MESSAGE = "%<project>s: %<file>s could not be checked: %<error>s"

        def initialize(project:, dir:, registry:, helper_names:)
          @project = project
          @dir = dir
          @registry = registry
          @helper_names = helper_names
        end

        def warnings = (@registry.components + @registry.views).flat_map { reads_of(_1) }

        private

        def reads_of(klass)
          path = Boto::Web::Compiler::Template.path_for(klass)
          analysis = Boto::Web::Compiler::Analysis.new(klass, registry: @registry, path:, helpers: @helper_names)
          analysis.call.server_reads.map do |read|
            format(READ_MESSAGE, project: @project, file: shown(path), line: read.line, source: read.source)
          end
        rescue Boto::Web::Compiler::Error, SystemCallError => error
          [format(BROKEN_MESSAGE, project: @project, file: shown(path), error: error.message)]
        end

        def shown(path) = path.delete_prefix("#{@dir}/")
      end
    end
  end
end
