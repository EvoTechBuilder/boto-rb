# frozen_string_literal: true

module Boto
  class Job
    # What the tasklets and the items of a batch share: the params of the job, the app of its project and failures.
    module BatchPart
      def self.included(base) = base.include(ProjectApp)

      attr_reader :params

      def initialize(params)
        @params = params.to_h { |key, value| [key.to_sym, value] }.freeze
      end

      private

      def failure(code, message = nil, **details) = Operation::Result.failure(code, message, **details)

      def must_implement(method_name)
        raise NotImplementedError, "#{self.class.name} must implement #{method_name}"
      end
    end
  end
end
