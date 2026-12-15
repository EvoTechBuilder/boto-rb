# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# connect(time_zone:) reaches the adapter through the pool: what is written and read goes through the write zone.
class TimeZoneTest < Minitest::Test
  TIME_DECODERS = [Boto::Orm::Decoder.for(:time, :sqlite)].freeze

  def setup
    @dir = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_pool_writes_the_zone_clock_and_reads_the_same_instant
    with_pool(time_zone: "-03:00") do |pool|
      time = Time.utc(2024, 1, 2, 3, 4, 5, 123_456)
      pool.execute("INSERT INTO stamps (id, at) VALUES (?, ?)", [1, time])

      assert_equal [["2024-01-02 00:04:05.123456"]], pool.select("SELECT at FROM stamps")
      assert_equal [[time]], pool.select("SELECT at FROM stamps", decoders: TIME_DECODERS)
    end
  end

  def test_pool_without_a_zone_writes_utc
    with_pool(time_zone: nil) do |pool|
      pool.execute("INSERT INTO stamps (id, at) VALUES (?, ?)", [1, Time.utc(2024, 1, 2, 3, 4, 5)])

      assert_equal [["2024-01-02 03:04:05.000000"]], pool.select("SELECT at FROM stamps")
    end
  end

  def test_tzinfo_zone_through_the_pool
    skip "tzinfo is not in the bundle" unless tzinfo_available?

    with_pool(time_zone: TZInfo::Timezone.get("America/Sao_Paulo")) do |pool|
      pool.execute("INSERT INTO stamps (id, at) VALUES (?, ?)", [1, Time.utc(2018, 7, 2, 12)])

      assert_equal [["2018-07-02 09:00:00.000000"]], pool.select("SELECT at FROM stamps")
    end
  end

  private

  def with_pool(time_zone:)
    pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'zone.sqlite3')}", size: 2, time_zone: time_zone)
    pool.execute("CREATE TABLE stamps (id INTEGER PRIMARY KEY, at TEXT)")
    yield pool
  ensure
    pool&.disconnect
  end

  def tzinfo_available?
    require "tzinfo"
    defined?(TZInfo::Timezone) ? true : false
  rescue LoadError
    false
  end
end
