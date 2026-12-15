# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Warnings::TimeZoneDstTest < Minitest::Test
  LISBON = "Europe/Lisbon"
  NOW = Time.utc(2026, 12, 15)
  MESSAGE = 'Botofile: time_zone "Europe/Lisbon" has daylight saving time and no database:; the repeated hour ' \
            'when it ends cannot be told apart in the database (use time_zone "Europe/Lisbon", database: "UTC")'

  def test_zone_with_daylight_saving_without_database_warns
    assert_equal [MESSAGE], warnings_for(time_zone: LISBON)
  end

  def test_database_in_utc_does_not_warn
    assert_empty warnings_for(time_zone: LISBON, database_time_zone: "UTC")
  end

  def test_zone_without_daylight_saving_does_not_warn
    assert_empty warnings_for(time_zone: "America/Sao_Paulo")
  end

  def test_missing_time_zone_does_not_warn
    assert_empty warnings_for(time_zone: nil)
  end

  private

  def warnings_for(time_zone:, database_time_zone: nil, clock: clock_at(NOW))
    Boto::CLI::Warnings::TimeZoneDst.new(time_zone:, database_time_zone:, clock:).warnings
  end

  def clock_at(time) = Struct.new(:now).new(time)
end
