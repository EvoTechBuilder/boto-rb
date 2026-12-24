# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # The job declarations and the perform_later calls of one project, read from its code files once per run.
      class JobIndex
        def initialize(project:, dir:, layout:)
          @project = project
          @dir = dir
          @layout = layout
        end

        def declarations = visitors.flat_map(&:declarations)

        def enqueues = visitors.flat_map(&:enqueues)

        private

        def visitors = @visitors ||= CodeFiles.list(dir: @dir, layout: @layout).map { read(it) }

        def read(file)
          source = File.read(File.join(@dir, file), encoding: Encoding::UTF_8)
          JobVisitor.read(source, path: File.join(@project.path, file))
        end
      end
    end
  end
end
