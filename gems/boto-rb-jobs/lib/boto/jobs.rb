# frozen_string_literal: true

require "boto"
require "boto/database"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
loader.setup

module Boto
  # Background jobs: the queue lives in the project's database and the application itself runs it.
  module Jobs
    class Error < StandardError; end
  end
end
