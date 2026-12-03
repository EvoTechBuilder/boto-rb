# frozen_string_literal: true

require "bundler"
require "pathname"

module Boto
  module CLI
    module Gemfiles
      # Reads a project's own Gemfile with the Bundler DSL and returns its gem declarations normalized.
      # Only evaluates the file: no resolution and no network access.
      class ProjectGemfile
        DEFAULT_REMOTE = "https://rubygems.org"
        GIT_REF_KEYS = %w[tag branch ref].freeze

        Declaration = Data.define(:name, :requirements, :source, :require, :platforms, :file, :line)

        # Bundler::Dsl subclass that remembers the line of each gem and the global sources, which Bundler
        # does not keep on the Dependency itself.
        class Reader < Bundler::Dsl
          attr_reader :lines, :global_remotes

          def initialize(path)
            super()
            @path = path
            @lines = {}
            @global_remotes = []
          end

          def gem(name, *args)
            @lines[name] = caller_locations.find { _1.path == @path }&.lineno
            super
          end

          def source(remote, *args, &block)
            @global_remotes << remote unless block
            super
          end
        end

        def initialize(path, root:)
          @root = Pathname.new(File.expand_path(root))
          @path = File.expand_path(path, @root)
        end

        def declarations
          return [] unless File.file?(@path)

          reader = evaluate
          reader.dependencies.map { declaration(_1, reader) }
        end

        def declares?(name) = declarations.any? { _1.name == name }

        private

        def evaluate
          reader = Reader.new(@path)
          reader.eval_gemfile(@path)
          reader
        rescue Bundler::GemfileError => error
          raise Error, "#{relative(@path)}: #{error.message}"
        end

        def declaration(dependency, reader)
          Declaration.new(
            name: dependency.name,
            requirements: requirements(dependency),
            source: source(dependency.source, reader),
            require: normalize_require(dependency.autorequire),
            platforms: dependency.platforms.map(&:to_sym).freeze,
            file: relative(@path),
            line: reader.lines[dependency.name]
          )
        end

        def requirements(dependency)
          return [].freeze if dependency.requirement.none?

          dependency.requirement.as_list.map(&:freeze).freeze
        end

        def source(source, reader)
          case source
          when nil then rubygems(reader.global_remotes.last || DEFAULT_REMOTE)
          when Bundler::Source::Rubygems then rubygems(source.remotes.first.to_s)
          when Bundler::Source::Git then git(source)
          when Bundler::Source::Path then path(source.path.to_s)
          else raise Error, "#{relative(@path)}: unsupported source #{source.class}"
          end
        end

        def rubygems(remote) = { type: :rubygems, remote: remote.delete_suffix("/") }.freeze

        def git(source)
          refs = GIT_REF_KEYS.filter_map { [_1.to_sym, source.options[_1]] if source.options.key?(_1) }
          { type: :git, uri: source.uri.to_s, **refs.to_h }.freeze
        end

        def path(path)
          absolute = File.expand_path(path, File.dirname(@path))
          { type: :path, path: Pathname.new(absolute).relative_path_from(@root).to_s }.freeze
        end

        # Bundler gives nil without `require:` and an empty list for `require: false`.
        def normalize_require(autorequire)
          return if autorequire.nil?

          autorequire.empty? ? false : autorequire.freeze
        end

        def relative(path) = Pathname.new(path).relative_path_from(@root).to_s
      end
    end
  end
end
