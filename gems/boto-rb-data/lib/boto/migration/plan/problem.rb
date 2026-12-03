# frozen_string_literal: true

module Boto
  module Migration
    class Plan
      # One thing wrong at a line of a migration file.
      Problem = Data.define(:line, :message)
    end
  end
end
