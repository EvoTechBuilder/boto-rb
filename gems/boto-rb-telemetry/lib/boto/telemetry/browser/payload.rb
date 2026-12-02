# frozen_string_literal: true

require "json"

module Boto
  module Telemetry
    module Browser
      # The batch the browser posts to the RUM endpoint, validated and cleaned. Pure: no IO, no clock.
      # Bad top-level data raises Invalid; a bad event is dropped alone, so one odd event keeps the batch.
      class Payload < Data.define(:route, :browser, :events)
        class Invalid < StandardError; end

        Vital = Data.define(:name, :value)
        Call = Data.define(:ref, :op, :status, :ms, :trace)
        Trace = Data.define(:id, :span, :start)
        JsError = Data.define(:kind, :message, :source, :stack, :unhandled)
        View = Data.define

        VERSION = 1
        MAX_BYTES = 64 * 1024
        MAX_EVENTS = 200
        MAX_ROUTE_LENGTH = 512
        MAX_REF_LENGTH = 128
        MAX_OP_LENGTH = 128
        MAX_KIND_LENGTH = 256
        MAX_MESSAGE_LENGTH = 1000
        MAX_SOURCE_LENGTH = 512
        MAX_STACK_LINES = 50
        MAX_MS = 60_000
        MAX_CLS = 10
        VITAL_LIMITS = { "LCP" => MAX_MS, "INP" => MAX_MS, "FCP" => MAX_MS, "TTFB" => MAX_MS, "CLS" => MAX_CLS }.freeze
        STATUS_RANGE = (100..599)
        TRACE_ID_PATTERN = /\A\h{32}\z/
        SPAN_ID_PATTERN = /\A\h{16}\z/
        ROUTE_CUT = /[?#]/
        BROWSER_PATTERN = /\A(Chrome|Edge|Firefox|Safari|Opera|Samsung Internet) (\d{1,4})\b/
        # The agent sends navigator.userAgent: only the family and the major version are kept. Order matters, since
        # Edge, Opera and Samsung Internet also carry "Chrome/", and Chrome carries "Safari/".
        USER_AGENT_PATTERNS = [
          ["Edge", %r{\bEdg(?:e|A|iOS)?/(\d{1,4})}],
          ["Opera", %r{\b(?:OPR|Opera)/(\d{1,4})}],
          ["Samsung Internet", %r{\bSamsungBrowser/(\d{1,4})}],
          ["Firefox", %r{\b(?:Firefox|FxiOS)/(\d{1,4})}],
          ["Chrome", %r{\b(?:Chrome|CriOS)/(\d{1,4})}],
          ["Safari", %r{\bVersion/(\d{1,4})[.\d]* (?:Mobile/\S+ )?Safari/}]
        ].freeze
        OTHER_BROWSER = "Other"

        def self.parse(body, operations:, filter:)
          Reader.new(operations: operations, filter: filter).read(body)
        end
      end
    end
  end
end
