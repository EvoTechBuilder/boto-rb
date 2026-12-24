# frozen_string_literal: true

require "async"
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

# The `repository` macro works in the classes that run a job and in the tasklets and items of a batch.
[Boto::Job, Boto::Job::Tasklet, Boto::Job::ItemReader, Boto::Job::ItemProcessor, Boto::Job::ItemWriter].each do |host|
  Boto::Repository::Accessors.register(host)
end
