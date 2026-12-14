# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Adds one line at the end of the Boto.configure block of a config file. Returns the file's new content,
      # or the same content when the line is already there.
      class ConfigBlock
        BLOCK = "Boto.configure do |app|"
        END_LINE = "end"
        NEW_FILE = "# frozen_string_literal: true\n\n#{BLOCK}\n  %s\n#{END_LINE}\n"
        STORAGE_LINE = /^\s*app\.storage\b/
        MISSING_BLOCK = "%s has no Boto.configure block to add the line to"
        ALREADY_SET = "%s already sets app.storage (change that line by hand)"

        # content: the file as it is, nil when it does not exist yet (then the file is created with the line).
        def self.add(content, line, path)
          return format(NEW_FILE, line) if content.nil?
          return content if content.match?(/^\s*#{Regexp.escape(line)}\s*$/)
          raise Error, format(ALREADY_SET, path) if content.match?(STORAGE_LINE)

          index = content.lines.rindex { _1.chomp == END_LINE }
          raise Error, format(MISSING_BLOCK, path) unless index && content.include?(BLOCK)

          content.lines.insert(index, "  #{line}\n").join
        end
      end
    end
  end
end
