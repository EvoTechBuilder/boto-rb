# frozen_string_literal: true

require "boto"
require "zeitwerk"

loader = Zeitwerk::Loader.for_gem_extension(Boto)
# Files that Boto::AutoPlugins loads by path; they define no constant.
loader.ignore("#{__dir__}/auto_plugins")
# The error classes stay Boto::Repository::NotFound and so on (public names), so their folder is collapsed.
loader.collapse("#{__dir__}/repository/errors")
# Each adapter loads its driver at the top; an app that uses one driver must not load the other.
loader.do_not_eager_load("#{__dir__}/orm/adapters")
loader.setup

module Boto
  # Repositories, the :database plugin and migrations, on Boto::Orm. Named Database, not Data, because
  # Data.define is used inside Boto by the core and by third-party plugins.
  module Database
  end
end

# The core does not know repositories: loading this gem gives its operations, endpoints and middlewares the
# `repository` declarations.
[Boto::Operation, Boto::Endpoint, Boto::Middleware].each { Boto::Repository::Accessors.register(it) }
