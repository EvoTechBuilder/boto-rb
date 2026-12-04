# frozen_string_literal: true

module Boto
  module CLI
    # Hands a run over to the bin/boto of the solution, so the solution's own bundle runs the command.
    class Dispatch
      VARIABLE = "BOTO_DISPATCHED"
      SCRIPT = File.join("bin", "boto")
      MARK = "1"

      def initialize(env: ENV, exec: ->(*command) { Kernel.exec(*command) })
        @env = env
        @exec = exec
      end

      def call(dir:, argv:)
        return if @env[VARIABLE]

        bin = dispatch_script(dir)
        return unless bin

        @env[VARIABLE] = MARK
        @exec.call(bin, *argv)
      end

      private

      def dispatch_script(dir)
        root = Workspace::SolutionRoot.find(dir)
        return unless root

        bin = File.join(root, SCRIPT)
        bin if File.file?(bin) && File.executable?(bin)
      end
    end
  end
end
