# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      module StorageConfig
        # A library and a spa keep no files: a storage.yml there means the project that stores them is elsewhere.
        # Failure: `boto check` exits 1.
        class Placement
          LIBRARY = "library"
          MESSAGE = "%<name>s: a %<template>s has no storage: move config/storage.yml " \
                    "to the project that stores the files"

          def initialize(project:, services:)
            @project = project
            @services = services
          end

          def failures
            return [] unless @services.present? && misplaced?

            [format(MESSAGE, name: @project.name, template: @project.template)]
          end

          private

          def misplaced?
            @project.template.to_s == LIBRARY || Boto::Templates.frontend?(@project.template)
          end
        end
      end
    end
  end
end
