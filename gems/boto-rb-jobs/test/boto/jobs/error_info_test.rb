# frozen_string_literal: true

require "test_helper"

module Boto
  module Jobs
    class ErrorInfoTest < Minitest::Test
      FailedResult = Struct.new(:code, :message)

      def test_keeps_the_class_and_the_first_backtrace_line
        error = raising(RuntimeError.new("boom"), ["app/jobs/report.rb:10", "app/other.rb:2"])

        assert_equal ["RuntimeError", nil, "app/jobs/report.rb:10"], ErrorInfo.from(error).binds
      end

      def test_never_keeps_the_message
        error = raising(RuntimeError.new("card 4111-secret"), ["x.rb:1"])

        refute_includes ErrorInfo.from(error).binds.join, "4111"
      end

      def test_a_failed_job_keeps_its_code
        error = Boto::Job::Failed.new(FailedResult.new("CARD_DECLINED", "declined"))

        assert_equal "CARD_DECLINED", ErrorInfo.from(error).code
      end

      def test_each_field_is_cut_to_its_column_size
        error = Boto::Job::Failed.new(FailedResult.new("c" * 300, "declined"))
        info = ErrorInfo.from(raising(error, ["l" * 600]))

        assert_equal [ErrorInfo::CODE_SIZE, ErrorInfo::LOCATION_SIZE], [info.code.size, info.location.size]
      end

      private

      def raising(exception, backtrace)
        exception.set_backtrace(backtrace)
        exception
      end
    end
  end
end
