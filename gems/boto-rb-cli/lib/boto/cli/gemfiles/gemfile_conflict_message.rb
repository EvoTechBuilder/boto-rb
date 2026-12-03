# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # The text of each conflict a merge can report. Fixed sentences live here so the wording is changed in one place.
      module GemfileConflictMessage
        VERSIONS_TITLE = "has conflicting versions across projects:"
        SOURCES_TITLE = "comes from different sources:"
        REQUIRE_TITLE = "has different require options:"
        PLATFORMS_TITLE = "has different platforms:"

        VERSIONS_CLOSING = "The solution runs in one process in development, so every project shares one version of each gem."
        SOURCES_CLOSING = "Use the same source in every project."
        OPTIONS_CLOSING = "Use the same options in every project."

        ANY_VERSION = "any version"
        ANY_PLATFORM = "any"
        LOCATION_GAP = 2

        def self.root_gem(declaration)
          "#{location(declaration)} declares \"#{declaration.name}\", which the solution's Gemfile already declares. " \
            "Remove it from the project's Gemfile."
        end

        def self.boto_pin(declaration, boto_version)
          "#{location(declaration)} pins \"#{declaration.name}\" to #{declaration.requirements.join(", ")}; " \
            "Boto gems follow the solution's version (~> #{boto_version}). Remove the version."
        end

        def self.versions(name, declarations)
          table(name, declarations, VERSIONS_TITLE, VERSIONS_CLOSING) do |declaration|
            declaration.requirements.empty? ? ANY_VERSION : declaration.requirements.join(", ")
          end
        end

        def self.sources(name, declarations)
          table(name, declarations, SOURCES_TITLE, SOURCES_CLOSING) { source_text(_1.source) }
        end

        def self.require_options(name, declarations)
          table(name, declarations, REQUIRE_TITLE, OPTIONS_CLOSING) { require_text(_1.require) }
        end

        def self.platforms(name, declarations)
          table(name, declarations, PLATFORMS_TITLE, OPTIONS_CLOSING) do |declaration|
            declaration.platforms.empty? ? ANY_PLATFORM : declaration.platforms.join(", ")
          end
        end

        def self.table(name, declarations, title, closing)
          width = declarations.map { location(_1).size }.max + LOCATION_GAP
          rows = declarations.map { "  #{location(_1).ljust(width)}#{yield(_1)}" }
          ["gem #{name.inspect} #{title}", *rows, closing].join("\n")
        end

        def self.location(declaration) = "#{declaration.file}:#{declaration.line}"

        def self.source_text(source)
          case source[:type]
          when :rubygems then source[:remote]
          when :git then git_text(source)
          when :path then "path #{source[:path]}"
          end
        end

        def self.git_text(source)
          refs = ProjectGemfile::GIT_REF_KEYS.map(&:to_sym).filter_map { "#{_1} #{source[_1]}" if source[_1] }
          text = "git #{source[:uri]}"
          refs.empty? ? text : "#{text} (#{refs.join(", ")})"
        end

        def self.require_text(value)
          case value
          when nil then "default"
          when false then "false"
          else value.join(", ")
          end
        end
      end
    end
  end
end
