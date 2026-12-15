# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # Boto::LocalTime without a time_zone in the Botofile works in UTC, which is rarely what the field means.
      # The files are read as plain text, as in SequelUsage. Only warns; nothing here fails.
      class LocalTimeWithoutZone
        RUBY_GLOB = "**/*.rb"
        TEST_PREFIX = "test/"
        LOCAL_TIME = /\bBoto::LocalTime\b/
        COMMENT_LINE = /\A\s*#/
        # Read as bytes: under a non-UTF-8 locale a file with accents would raise on the regexp; the pattern is ASCII.
        BINARY = "rb"
        MESSAGE = "%<path>s:%<line>s: Boto::LocalTime without time_zone in the Botofile works in UTC; " \
                  'declare time_zone "<zone>" in the Botofile'

        def initialize(project:, dir:, time_zone:)
          @project = project
          @dir = dir
          @time_zone = time_zone
        end

        def warnings
          return [] if @time_zone

          code_files.flat_map { local_time_warnings(it) }
        end

        private

        def code_files = Dir.glob(RUBY_GLOB, base: @dir).reject { it.start_with?(TEST_PREFIX) }

        def local_time_warnings(file)
          path = File.join(@project.path, file)
          File.foreach(File.join(@dir, file), mode: BINARY).with_index(1).filter_map do |line, number|
            format(MESSAGE, path: path, line: number) if local_time_code?(line)
          end
        end

        def local_time_code?(line)
          LOCAL_TIME.match?(line) && !COMMENT_LINE.match?(line)
        end
      end
    end
  end
end
