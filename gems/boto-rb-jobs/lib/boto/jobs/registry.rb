# frozen_string_literal: true

module Boto
  module Jobs
    # The job classes of one project that the running code still defines. Built once per instance.
    class Registry
      def initialize(namespace)
        @prefix = "#{namespace.name}::"
      end

      def jobs = @jobs ||= build_jobs.freeze

      # Looks the name up in the list, so a text from outside never becomes a constant.
      def fetch(name)
        jobs.find { |job| job.name == name.to_s }
      end

      private

      def build_jobs
        descendants(Job).select { |job| owned?(job) }.sort_by(&:name)
      end

      def descendants(klass)
        klass.subclasses.flat_map { |child| [child, *descendants(child)] }
      end

      def owned?(job)
        job.name&.start_with?(@prefix) && current?(job)
      end

      # After a reload the old class stays in memory under the same name, but the constant points to the new one.
      def current?(job)
        Object.const_defined?(job.name) && Object.const_get(job.name).equal?(job)
      end
    end
  end
end
