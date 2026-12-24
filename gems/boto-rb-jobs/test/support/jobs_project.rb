# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# A project namespace for the tests that do not boot a solution: the :jobs plugin attached and the context bound the
# way Boot binds it. A test names its namespace and removes it, and its folder, in teardown.
module JobsProject
  # The perform of a test job that does nothing. Included, not written in the job's block, so no method nests a def.
  module Performs
    def perform(**) = nil
  end

  module_function

  # A folder with the config/database.yml that the plugin needs. The caller removes it.
  def project_dir
    dir = Dir.mktmpdir("boto-jobs")
    FileUtils.mkdir_p(File.join(dir, "config"))
    File.write(File.join(dir, "config", "database.yml"), "test:\n  url: \"sqlite::memory:\"\n")
    dir
  end

  def create_namespace(name) = Object.const_set(name, Module.new)

  def remove_namespace(name)
    Object.send(:remove_const, name) if Object.const_defined?(name, false)
  end

  # Attaches the plugin as App#start does, then binds the context with that plugin, as Boot does.
  def attach(namespace, plugin)
    plugin.attach(Data.define(:title).new(title: namespace.name))
    bind(namespace, [plugin])
    plugin
  end

  def bind(namespace, plugins)
    context = Boto::ProjectContext.new(name: namespace.name, env_name: "test", env: nil, plugins: plugins)
    namespace.extend(Boto::ProjectApp::Namespace).bind_app(context)
  end
end
