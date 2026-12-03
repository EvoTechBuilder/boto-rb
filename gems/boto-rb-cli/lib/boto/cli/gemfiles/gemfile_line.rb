# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # One `gem` line of Gemfile.projects. Options come in a fixed order so the generated file diffs cleanly.
      class GemfileLine < Data.define(:name, :requirements, :source, :require, :platforms, :groups)
        def to_s
          ["gem #{name.inspect}", *requirements.map(&:inspect), *source_options, *require_options,
           *platform_options, "group: #{groups.inspect}"].join(", ")
        end

        private

        def source_options
          case source[:type]
          when :rubygems then rubygems_options
          when :git then git_options
          when :path then ["path: #{source[:path].inspect}"]
          end
        end

        def rubygems_options
          remote = source[:remote]
          remote == ProjectGemfile::DEFAULT_REMOTE ? [] : ["source: #{remote.inspect}"]
        end

        def git_options
          refs = ProjectGemfile::GIT_REF_KEYS.map(&:to_sym).filter_map do |key|
            "#{key}: #{source[key].inspect}" if source[key]
          end
          ["git: #{source[:uri].inspect}", *refs]
        end

        def require_options
          case self.require
          when nil then []
          when false then ["require: false"]
          else ["require: #{single_or_list(self.require).inspect}"]
          end
        end

        def single_or_list(list) = list.one? ? list.first : list

        def platform_options
          platforms.empty? ? [] : ["platforms: #{platforms.inspect}"]
        end
      end
    end
  end
end
