# frozen_string_literal: true

module Boto
  module Migration
    # Reads one migration file and returns the definition its define call made. The file is evaluated on a fresh
    # object, so nothing it defines outlives the call.
    module Loader
      MISSING_DEFINE = "%s must return Boto::Migration.define { }"

      module_function

      def definition(path, ids:)
        loaded = Object.new.instance_eval(File.read(path), path)
        raise ArgumentError, format(MISSING_DEFINE, File.basename(path)) unless loaded.is_a?(Dsl::Definition)

        loaded.bind(ids)
      end
    end
  end
end
