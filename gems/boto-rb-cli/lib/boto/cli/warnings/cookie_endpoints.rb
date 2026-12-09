# frozen_string_literal: true

require "prism"

module Boto
  module CLI
    module Warnings
      # The endpoint classes of a project's endpoints folder, as CookieEndpoint facts. The files are read with Prism,
      # so nothing is loaded; a class that does not inherit Boto::Endpoint is not an endpoint here.
      class CookieEndpoints
        RUBY_TREE = "**/*.rb"
        ENDPOINT_SUPERCLASS = "Boto::Endpoint"

        def initialize(project:, dir:)
          @dir = dir
          @layout = Boto::ProjectLayout.new(project, dir: dir)
        end

        def all = files.flat_map { endpoints_in(_1) }

        private

        def files
          folder = @layout.folder(:endpoints)
          Dir.glob(RUBY_TREE, base: File.join(@dir, folder)).sort.map { File.join(folder, _1) }
        end

        def endpoints_in(relative)
          tree = Prism.parse(File.read(File.join(@dir, relative), encoding: Encoding::UTF_8)).value
          ViewSource.nodes(tree, Prism::ClassNode).select { endpoint?(_1) }
                    .map { CookieEndpoint.from(_1, file: relative) }
        end

        def endpoint?(class_node) = class_node.superclass&.slice == ENDPOINT_SUPERCLASS
      end
    end
  end
end
