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
      freeze
    end

    def utc? = UTC_NAMES.include?(name)

    def now(clock: SYSTEM_CLOCK)
      clock.call.getlocal(tzinfo)
    end

    def today(clock: SYSTEM_CLOCK)
      now(clock: clock).to_date
    end

    def local(year, month = 1, day = 1, hour = 0, minute = 0, second = 0)
      utc = tzinfo.local_to_utc(Time.utc(year, month, day, hour, minute, second), true)
      utc.getlocal(tzinfo)
    rescue TZInfo::PeriodNotFound
      raise InvalidTime, "must be a valid time in #{name}"
    end

    def at(time)
      time.getlocal(tzinfo)
    end

    def to_s = name

    def inspect = "#<#{self.class} #{name}>"
  end
end
