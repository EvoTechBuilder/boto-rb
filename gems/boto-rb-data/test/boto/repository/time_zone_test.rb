# frozen_string_literal: true

require "test_helper"

module TimeZoneRepositoryShop
  class Stay < Boto::Model
    timestamps false
    field :starts_at, Boto::LocalTime
    field :booked_at, Time
  end

  class Visit < Boto::Model
    field :starts_at, Boto::LocalTime
  end

  Note = Data.define(:id, :body, :created_at, :updated_at)

  class StayRepository < Boto::Repository
    entity Stay
    table :tz_stays
  end

  class VisitRepository < Boto::Repository
    entity Visit
    table :tz_visits
  end

  class NoteRepository < Boto::Repository
    entity Note
    table :tz_notes
  end
end

TimeZoneRepositoryShop::Stay.compile!(ids: :integer)

# The application zone decides the timestamp type when a model compiles, so models with timestamps compile inside the
# test, after the zone is set. The zones are restored when the test ends. The PostgreSQL subclasses reuse these tests
# with a PostgreSQL pool (BOTO_TEST_POSTGRES_URL).
module TimeZoneRepositorySupport
  INSTANT = Time.utc(2026, 11, 27, 12)
  SAO_PAULO = "America/Sao_Paulo"
  # The clock text the table holds, read with a CAST so SQLite and PostgreSQL give the same text (no microseconds).
  SAO_PAULO_TEXT = "2026-11-27 09:00:00"
  UTC_TEXT = "2026-11-27 12:00:00"
  CLOCK_LENGTH = SAO_PAULO_TEXT.length
  SQLITE_TABLES = [
    "CREATE TABLE tz_stays (id INTEGER PRIMARY KEY, starts_at TIMESTAMP, booked_at TIMESTAMP)",
    "CREATE TABLE tz_visits (id INTEGER PRIMARY KEY, starts_at TIMESTAMP, created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE tz_notes (id INTEGER PRIMARY KEY, body VARCHAR(255), created_at TIMESTAMP, updated_at TIMESTAMP)"
  ].freeze

  # Sets the zones the way the boot does, opens the pool with the write zone the plugin passes, and prepares the
  # repository. model is compiled after the application zone is set (nil for a Data entity).
  def use_zones(application:, database:, repository:, model: nil)
    @saved_zones = [Boto::TimeZone.application, Boto.database_time_zone]
    Boto::TimeZone.application = Boto::TimeZone.find(application)
    zone = Boto::TimeZone.find(database)
    Boto.database_time_zone = zone
    @pool = open_pool(zone.utc? ? nil : zone.tzinfo)
    Boto::Database::Connections.register(TimeZoneRepositoryShop, @pool)
    model&.compile!(ids: :integer)
    repository.prepare!(@pool)
    @repository = repository
  end

  def open_pool(time_zone) = MemoryPool.open(*SQLITE_TABLES, time_zone: time_zone)

  # Rows of the columns as the table holds them: the clock, without the fraction SQLite adds.
  def clock_rows(columns, table)
    casts = columns.split(", ").map { "CAST(#{it} AS TEXT)" }.join(", ")
    @pool.select("SELECT #{casts} FROM #{table}").map { |row| row.map { it.to_s[0, CLOCK_LENGTH] } }
  end

  def finish_zones
    return unless @saved_zones

    Boto::TimeZone.application, Boto.database_time_zone = @saved_zones
    @repository.clock = nil
    Boto::Database::Connections.unregister(TimeZoneRepositoryShop)
    @pool.disconnect
  end
end

class TimeZoneRepositoryTest < Minitest::Test
  include TimeZoneRepositorySupport

  STAY = TimeZoneRepositoryShop::StayRepository

  def teardown = finish_zones

  def test_utc_zones_store_and_read_as_before
    found = round_trip(application: "UTC", database: "UTC")

    assert_equal [[UTC_TEXT, UTC_TEXT]], raw_stays
    assert_equal "+00:00", found.starts_at.strftime("%:z")
    assert_equal INSTANT, found.starts_at
    assert_equal INSTANT, found.booked_at
  end

  def test_application_and_database_in_sao_paulo
    found = round_trip(application: SAO_PAULO, database: SAO_PAULO)

    assert_equal [[SAO_PAULO_TEXT, SAO_PAULO_TEXT]], raw_stays
    assert_equal "-03:00", found.starts_at.strftime("%:z")
    assert_equal INSTANT, found.starts_at
    assert_equal INSTANT, found.booked_at
  end

  def test_application_in_sao_paulo_and_database_in_utc
    found = round_trip(application: SAO_PAULO, database: "UTC")

    assert_equal [[UTC_TEXT, UTC_TEXT]], raw_stays
    assert_equal "-03:00", found.starts_at.strftime("%:z")
    assert_equal INSTANT, found.starts_at
    assert_equal INSTANT, found.booked_at
  end

  private

  def round_trip(application:, database:)
    use_zones(application:, database:, repository: STAY, model: TimeZoneRepositoryShop::Stay)
    STAY.create(starts_at: INSTANT, booked_at: INSTANT)
    STAY.find(1)
  end

  def raw_stays = clock_rows("starts_at, booked_at", "tz_stays")
end

class TimeZoneTimestampsTest < Minitest::Test
  include TimeZoneRepositorySupport

  VISIT = TimeZoneRepositoryShop::VisitRepository
  NOTE = TimeZoneRepositoryShop::NoteRepository

  def teardown = finish_zones

  def test_created_at_is_the_write_zone_clock_in_sao_paulo
    use_zones(application: SAO_PAULO, database: SAO_PAULO, repository: VISIT, model: TimeZoneRepositoryShop::Visit)
    VISIT.clock = -> { INSTANT }

    record = VISIT.create(starts_at: INSTANT)

    assert_equal "-03:00", record.created_at.strftime("%:z")
    assert_equal INSTANT, record.created_at
    assert_equal [[SAO_PAULO_TEXT]], clock_rows("created_at", "tz_visits")
  end

  def test_created_at_is_utc_when_the_database_is_utc
    use_zones(application: SAO_PAULO, database: "UTC", repository: VISIT, model: TimeZoneRepositoryShop::Visit)
    VISIT.clock = -> { INSTANT }

    VISIT.create(starts_at: INSTANT)

    assert_equal [[UTC_TEXT]], clock_rows("created_at", "tz_visits")
    assert_equal "-03:00", VISIT.find(1).created_at.strftime("%:z")
  end

  def test_updated_at_is_the_write_zone_clock_in_sao_paulo
    use_zones(application: SAO_PAULO, database: SAO_PAULO, repository: VISIT, model: TimeZoneRepositoryShop::Visit)
    VISIT.clock = -> { INSTANT }
    VISIT.create(starts_at: INSTANT)

    VISIT.update(1, starts_at: INSTANT + 3600)

    assert_equal [[SAO_PAULO_TEXT]], clock_rows("updated_at", "tz_visits")
  end

  def test_data_entities_stamp_in_the_write_zone
    use_zones(application: SAO_PAULO, database: SAO_PAULO, repository: NOTE)
    NOTE.clock = -> { INSTANT }

    NOTE.create(body: "oi")

    assert_equal [[SAO_PAULO_TEXT, SAO_PAULO_TEXT]], clock_rows("created_at, updated_at", "tz_notes")
  end
end

# The same tests on PostgreSQL: the timestamp column is read and written in the write zone by the pool's type map.
module TimeZonePostgresSupport
  URL = ENV.fetch("BOTO_TEST_POSTGRES_URL", nil)
  POSTGRES_TABLES = [
    "DROP TABLE IF EXISTS tz_stays, tz_visits, tz_notes",
    "CREATE TABLE tz_stays (id SERIAL PRIMARY KEY, starts_at TIMESTAMP, booked_at TIMESTAMP)",
    "CREATE TABLE tz_visits (id SERIAL PRIMARY KEY, starts_at TIMESTAMP, created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE tz_notes (id SERIAL PRIMARY KEY, body VARCHAR(255), created_at TIMESTAMP, updated_at TIMESTAMP)"
  ].freeze

  def setup
    skip "set BOTO_TEST_POSTGRES_URL to run the PostgreSQL time zone tests" unless URL
  end

  private

  def open_pool(time_zone)
    pool = Boto::Orm.connect(URL, time_zone: time_zone)
    POSTGRES_TABLES.each { pool.execute(it) }
    pool
  end
end

class TimeZoneRepositoryPostgresTest < TimeZoneRepositoryTest
  include TimeZonePostgresSupport
end

class TimeZoneTimestampsPostgresTest < TimeZoneTimestampsTest
  include TimeZonePostgresSupport
end
