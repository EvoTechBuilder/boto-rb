# frozen_string_literal: true

require "shellwords"

module Boto
  module CLI
    module Credentials
      # Opens a file in the user's editor: VISUAL first, then EDITOR. The process runner is injected for tests.
      class Editor
        VARIABLES = %w[VISUAL EDITOR].freeze
        MISSING_MESSAGE = %(no editor: set VISUAL or EDITOR, e.g. EDITOR="code --wait" boto credentials edit)
        INVALID_MESSAGE = "VISUAL or EDITOR is not a valid command line"
        FAILED_MESSAGE = "the editor did not finish successfully, nothing was saved"

        def initialize(env:, process_runner:)
          @env = env
          @process_runner = process_runner
        end

        def edit(path)
          command = command_words
          raise Error, MISSING_MESSAGE unless command
          raise Error, FAILED_MESSAGE unless process_runner.call(*command, path) == true
        end

        private

        attr_reader :env, :process_runner

        def command_words
          value = VARIABLES.map { |name| env[name].to_s.strip }.find { |text| !text.empty? }
          Shellwords.split(value) if value
        rescue ArgumentError
          raise Error, INVALID_MESSAGE
        end
      end
    end
  end
end
