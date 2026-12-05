# frozen_string_literal: true

# Doubles for the Tailwind process and the gem lookup: no binary and no bundle are needed.
module StyleFakes
  # Writes the -o file like the binary does, and records each call.
  class Runner
    attr_reader :calls

    def initialize(stderr: "", success: true)
      @stderr = stderr
      @success = success
      @calls = []
    end

    def call(args, chdir:)
      @calls << [args, chdir]
      File.write(args[args.index("-o") + 1], "/* compiled */\n")
      [@stderr, @success]
    end
  end

  # Stands in for Gem::Specification: the tailwindcss-ruby gem is installed or not.
  class Specs
    def initialize(installed:)
      @installed = installed
    end

    def find_all_by_name(_name) = @installed ? [:spec] : []
  end
end
