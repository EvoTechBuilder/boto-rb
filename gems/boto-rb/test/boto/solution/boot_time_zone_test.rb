# frozen_string_literal: true

require "test_helper"
require "stringio"

class Boto::BootTimeZoneTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/shop", __dir__)
  ZONES_LINE = %(time_zone "America/Sao_Paulo", database: "UTC"\n)

  def setup
    @application = Boto::TimeZone.application
    @database_time_zone = Boto.database_time_zone
    @boot = nil
  end

  def teardown
    @boot&.shutdown
    Boto::TimeZone.application = @application
    Boto.database_time_zone = @database_time_zone
  end

  def test_boot_applies_the_solution_zones_before_loading_projects
    boot_from("#{ZONES_LINE}#{fixture_source}")

    @boot.load("orders")

    assert_equal "America/Sao_Paulo", Boto::TimeZone.application.name
    assert_equal "UTC", Boto.database_time_zone.name
  end

  def test_boot_without_zones_uses_utc_for_both
    @boot = Boto::Boot.new(Boto::Botofile.parse(fixture_source), root: FIXTURE, env: {}, warn_output: StringIO.new)

    @boot.load("orders")

    assert_equal %w[UTC UTC], [Boto::TimeZone.application.name, Boto.database_time_zone.name]
  end

  def test_database_time_zone_follows_the_application_zone_without_database
    boot_from("time_zone \"America/Sao_Paulo\"\n#{fixture_source}")

    @boot.load("orders")

    assert_equal ["America/Sao_Paulo", "America/Sao_Paulo"],
                 [Boto::TimeZone.application.name, Boto.database_time_zone.name]
  end

  private

  def boot_from(source)
    @boot = Boto::Boot.new(Boto::Botofile.parse(source), root: FIXTURE, env: {}, warn_output: StringIO.new)
  end

  def fixture_source
    File.read(File.join(FIXTURE, "Botofile"))
  end
end
