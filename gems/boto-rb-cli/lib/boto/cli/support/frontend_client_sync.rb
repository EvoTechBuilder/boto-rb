# frozen_string_literal: true

require "fileutils"
require "json"
require "stringio"

module Boto
  module CLI
    # The only piece that writes or compares the src/api/ of a frontend (proposta 0040). Each reference of the
    # frontend gets a folder with the client generated from that reference's OpenAPI document.
    class FrontendClientSync
      API_DIR = "src/api"

      # document_for receives the reference name and returns its OpenAPI document (the real boot by default).
      # apps (a Boot or the Reloader of boto run) reuses the apps already loaded: booting the same solution
      # twice in one process makes Zeitwerk refuse the second loader.
      def initialize(root:, solution:, err:, document_for: nil, apps: nil)
        @root = root
        @solution = solution
        @err = err
        @apps = apps
        @document_for = document_for || method(:openapi_document)
      end

      # Paths are relative to the frontend, e.g. "src/api/pedidos/client.ts".
      def expected(name)
        find_project(name).refs.flat_map { |ref| client_files(ref) }.to_h
      end

      # Writes under dir, which may be a copy of the solution with the same layout (the deploy prepare OUT).
      def write(name, dir: @root)
        project = find_project(name)
        base = File.join(dir, project.path)
        orphan_folders(project, base).each { FileUtils.rm_rf(File.join(base, API_DIR, _1)) }
        expected(name).each { |path, source| write_file(File.join(base, path), source) }
      end

      # Files that are missing or differ from the expected ones, plus files in folders of removed references.
      def stale(name)
        project = find_project(name)
        base = File.join(@root, project.path)
        changed = expected(name).reject { |path, source| fresh?(File.join(base, path), source) }.keys
        changed + orphan_files(project, base)
      end

      private

      def find_project(name) = @solution.project(name)

      def client_files(ref)
        document = @document_for.call(ref)
        TypeScriptClient.new(document, ref: ref).files.map { |file, source| ["#{API_DIR}/#{ref}/#{file}", source] }
      end

      def openapi_document(ref)
        return loaded_document(ref) if @apps

        out = StringIO.new
        Commands::Openapi.new([ref], out: out, err: @err, cwd: @root).call
        JSON.parse(out.string)
      end

      def loaded_document(ref)
        app = @apps.app(ref, env_name: Commands::Openapi::ENV_NAME)
        Boto::OpenAPI.generate(app, title: ref, version: Commands::Openapi::DEFAULT_API_VERSION)
      end

      def fresh?(file, source) = File.file?(file) && File.read(file) == source

      def write_file(file, source)
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, source)
      end

      # Only folders directly under src/api/ whose name is not a reference: nothing outside that folder is touched.
      def orphan_folders(project, base)
        api = File.join(base, API_DIR)
        return [] unless File.directory?(api)

        Dir.children(api).sort.select { |entry| File.directory?(File.join(api, entry)) && !project.refs.include?(entry) }
      end

      def orphan_files(project, base)
        orphan_folders(project, base).flat_map do |folder|
          folder_dir = File.join(base, API_DIR, folder)
          Dir.glob("**/*", base: folder_dir).select { File.file?(File.join(folder_dir, _1)) }
                                            .map { "#{API_DIR}/#{folder}/#{_1}" }
        end
      end
    end
  end
end
