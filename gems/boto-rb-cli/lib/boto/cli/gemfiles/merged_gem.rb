# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # Joins the declarations of one gem from every project into a single line, and lists what blocks the join.
      class MergedGem
        # One declaration together with the group (project) that declares it.
        Occurrence = Data.define(:group, :declaration)

        BOTO_GEM_PREFIX = "boto-rb"

        def initialize(name, occurrences, boto_version:, root_gems:)
          @name = name
          @occurrences = occurrences
          @boto_version = boto_version
          @root_gems = root_gems
        end

        def conflicts
          return declarations.map { GemfileConflictMessage.root_gem(_1) } if @root_gems.include?(@name)

          boto_pin_conflicts + [version_conflict, source_conflict, require_conflict, platforms_conflict].compact
        end

        def line
          declaration = declarations.first
          GemfileLine.new(name: @name, requirements: merged_requirements, source: declaration.source,
                          require: declaration.require, platforms: declaration.platforms,
                          groups: @occurrences.map(&:group).uniq.sort)
        end

        private

        def declarations = @occurrences.map(&:declaration)

        def boto_gem? = @name.start_with?(BOTO_GEM_PREFIX)

        def boto_requirements = ["~> #{@boto_version}"]

        # Boto gems always follow the solution's version, so only the requirement that is not the pin is an error.
        def boto_pin_conflicts
          return [] unless boto_gem?

          declarations
            .select { _1.requirements.any? && _1.requirements != boto_requirements }
            .map { GemfileConflictMessage.boto_pin(_1, @boto_version) }
        end

        def version_requirements(declaration)
          boto_gem? ? boto_requirements : declaration.requirements
        end

        def merged_requirements = declarations.flat_map { version_requirements(_1) }.uniq

        def version_conflict
          return if VersionRange.satisfiable?(merged_requirements)

          GemfileConflictMessage.versions(@name, declarations)
        end

        def source_conflict
          GemfileConflictMessage.sources(@name, declarations) if differ?(declarations.map(&:source))
        end

        def require_conflict
          GemfileConflictMessage.require_options(@name, declarations) if differ?(declarations.map(&:require))
        end

        def platforms_conflict
          return unless differ?(declarations.map { _1.platforms.sort })

          GemfileConflictMessage.platforms(@name, declarations)
        end

        def differ?(values) = values.uniq.size > 1
      end
    end
  end
end
