# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # What a job needs in its project before it runs: the gem in its Gemfile and the :jobs plugin that gives it a
      # queue. The generators still write the files; the notes say what is missing.
      class JobRequirements
        GEM = "boto-rb-jobs"
        PLUGIN = :jobs
        GEM_NOTE = %(note: %<project>s does not declare gem "boto-rb-jobs" in its Gemfile ) \
                   "(add it, then run boto bundle)"
        PLUGIN_NOTE = "note: %<project>s has no :jobs plugin (add plugin.use :jobs to its config/plugins.rb)"

        def initialize(project:, gem_declared:, plugin_enabled:)
          @project = project
          @gem_declared = gem_declared
          @plugin_enabled = plugin_enabled
        end

        def notes
          [(format(GEM_NOTE, project: @project) unless @gem_declared),
           (format(PLUGIN_NOTE, project: @project) unless @plugin_enabled)].compact
        end
      end
    end
  end
end
