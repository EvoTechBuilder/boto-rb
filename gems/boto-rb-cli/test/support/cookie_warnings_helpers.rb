# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# Endpoint files written to a temporary webapi project, read the way boto check reads them.
module CookieWarningsHelpers
  PROJECT = "orders"
  ENDPOINTS_FOLDER = "endpoints"

  # The plugins a production configuration declares, as the warnings ask it (declared? is all they use).
  Declared = Data.define(:names) do
    def declared?(name) = names.include?(name)
  end

  def project = Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1)

  # files: { "file.rb" => source } under the endpoints folder; returns the CookieEndpoint facts of them.
  def cookie_endpoints(files)
    Dir.mktmpdir do |dir|
      files.each do |relative, source|
        path = File.join(dir, ENDPOINTS_FOLDER, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, source)
      end
      Boto::CLI::Warnings::CookieEndpoints.new(project: project, dir: dir).all
    end
  end
end
