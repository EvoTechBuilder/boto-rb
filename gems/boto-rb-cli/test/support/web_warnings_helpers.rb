# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# A web project in a temporary folder, flat (its folders at the root) unless a src/ folder is written. The files are
# relative to the project folder.
module WebWarningsHelpers
  PROJECT = "painel"
  # The pub/sub check reads only declared?, so a set of names stands for the production configuration.
  Configuration = Struct.new(:names) do
    def declared?(name) = names.include?(name)
  end

  private

  def with_web_project(files)
    Dir.mktmpdir do |dir|
      files.each { |relative, body| write_web_file(dir, relative, body) }
      project = Boto::Project.new(name: PROJECT, template: :web, refs: [], line: 1, paths: {})
      yield Boto::ProjectLayout.new(project, dir: dir), dir
    end
  end

  def write_web_file(dir, relative, body)
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end
end
