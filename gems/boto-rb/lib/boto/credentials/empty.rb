# frozen_string_literal: true

module Boto
  class Credentials
    # The project has no credentials file: every read is nil or a KeyError that says how to create one.
    class Empty < Credentials
      HINT = " (run boto credentials edit %<project>s)"

      def initialize(project:) = super({}, project:)

      private

      def missing_message(path) = super + format(HINT, project: @project)
    end
  end
end
