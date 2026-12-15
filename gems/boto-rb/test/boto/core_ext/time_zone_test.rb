# frozen_string_literal: true

require "test_helper"

module Boto
  module CoreExt
    class TimeZoneTest < Minitest::Test
      SAO_PAULO = "America/Sao_Paulo"

      def test_time_zone_is_the_application_zone_by_default
        assert_instance_of Boto::TimeZone, Time.zone
        assert_equal "UTC", Time.zone.name
      end

      def test_time_zone_follows_use_inside_the_block
        Boto::TimeZone.use(SAO_PAULO) do
          assert_equal SAO_PAULO, Time.zone.name
        end
      end

      def test_instance_zone_keeps_the_ruby_behavior
        assert_equal "UTC", Time.utc(2026).zone
        refute_kind_of Boto::TimeZone, Time.now.zone
      end

      def test_install_refuses_a_target_that_already_defines_zone
        target = Class.new { def self.zone = :other }

        error = assert_raises(Boto::TimeZone::ConflictError) { TimeZone.install(target) }

        assert_includes error.message, __FILE__
      end

      def test_install_names_a_native_owner_when_there_is_no_source_location
        target = Class.new { define_singleton_method(:zone, Module.instance_method(:name)) }

        error = assert_raises(Boto::TimeZone::ConflictError) { TimeZone.install(target) }

        assert_includes error.message, TimeZone::NATIVE_OWNER
      end

      def test_install_twice_on_the_same_target_does_not_raise
        target = Class.new

        TimeZone.install(target)
        TimeZone.install(target)

        assert_instance_of Boto::TimeZone, target.zone
      end
    end
  end
end
