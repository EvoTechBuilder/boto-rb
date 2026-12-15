# frozen_string_literal: true

require "date"
require "did_you_mean"
require "tzinfo"

module Boto
  # Fuso de horário imutável sobre o TZInfo. A aplicação tem um fuso; um `use` troca o da fiber atual.
  class TimeZone
    class UnknownError < ArgumentError; end
    class InvalidTime < ArgumentError; end
    class MissingDataError < StandardError; end

    DEFAULT_APPLICATION = "UTC"
    FIBER_KEY = :boto_time_zone
    SYSTEM_CLOCK = Time.method(:now)
    TRANSITION_MARGIN = 86_400
    UTC_NAMES = %w[UTC Etc/UTC].freeze
    MISSING_DATA_MESSAGE = 'no time zone data found; add gem "tzinfo-data" to the Gemfile'
    # Só nomes válidos entram: o cache cresce até o número de fusos existente.
    # Sem Mutex: uma construção concorrente só repete o trabalho, e o resultado é igual.
    CACHE = {} # rubocop:disable Style/MutableConstant -- the cache is the one mutable piece, by design

    class << self
      def find(name)
        CACHE[name] ||= build(name)
      end

      def application
        @application ||= find(DEFAULT_APPLICATION)
      end

      attr_writer :application

      def current
        Fiber[FIBER_KEY] || application
      end

      def use(name_or_zone)
        zone = name_or_zone.is_a?(self) ? name_or_zone : find(name_or_zone)
        previous = Fiber[FIBER_KEY]
        Fiber[FIBER_KEY] = zone
        begin
          yield
        ensure
          Fiber[FIBER_KEY] = previous
        end
      end

      private

      def build(name, source: TZInfo::Timezone)
        new(source.get(name))
      rescue TZInfo::InvalidTimezoneIdentifier
        raise UnknownError, unknown_message(name)
      rescue TZInfo::DataSourceNotFound
        raise MissingDataError, MISSING_DATA_MESSAGE
      end

      def unknown_message(name)
        suggestion = DidYouMean::SpellChecker.new(dictionary: TZInfo::Timezone.all_identifiers).correct(name).first
        message = "unknown time zone #{name.inspect}"
        suggestion ? "#{message}; did you mean #{suggestion.inspect}?" : message
      end
    end

    attr_reader :name, :tzinfo

    def initialize(tzinfo)
      @tzinfo = tzinfo
      @name = tzinfo.identifier
      @utc = UTC_NAMES.include?(@name)
      # The offset period last used: [first second, end second, offset]. Replaced whole, so a fiber never sees half.
      @period = [nil]
      freeze
    end

    def utc? = @utc

    def now(clock: SYSTEM_CLOCK)
      at(clock.call)
    end

    def today(clock: SYSTEM_CLOCK)
      now(clock: clock).to_date
    end

    # Away from a transition the cached offset is the only answer; near one, TZInfo resolves the gap and the overlap.
    def local(year, month = 1, day = 1, hour = 0, minute = 0, second = 0)
      clock = Time.utc(year, month, day, hour, minute, second)
      return clock if @utc

      offset = offset_at(clock)
      utc = clock - offset
      clear_of_transitions?(utc) ? utc.getlocal(offset) : resolve_local(clock)
    end

    # A fixed offset, not the TZInfo zone: getlocal with the zone object allocates a dozen objects per call.
    def at(time)
      return time.getutc if @utc

      time.getlocal(offset_at(time))
    end

    def to_s = name

    def inspect = "#<#{self.class} #{name}>"

    private

    def resolve_local(clock)
      utc = tzinfo.local_to_utc(clock, true)
      utc.getlocal(offset_at(utc))
    rescue TZInfo::PeriodNotFound
      raise InvalidTime, "must be a valid time in #{name}"
    end

    def offset_at(time)
      seconds = time.to_i
      period = @period[0]
      return period[2] if period && seconds >= period[0] && seconds < period[1]

      @period[0] = cached_period(tzinfo.period_for(time))
      @period[0][2]
    end

    # No transition moves the clock by a day, so a period that holds a day on each side has one reading of the clock.
    def clear_of_transitions?(utc)
      period = @period[0]
      seconds = utc.to_i
      seconds - TRANSITION_MARGIN >= period[0] && seconds + TRANSITION_MARGIN < period[1]
    end

    def cached_period(period)
      first = period.starts_at&.to_i || -Float::INFINITY
      last = period.ends_at&.to_i || Float::INFINITY
      [first, last, period.utc_total_offset].freeze
    end
  end
end
