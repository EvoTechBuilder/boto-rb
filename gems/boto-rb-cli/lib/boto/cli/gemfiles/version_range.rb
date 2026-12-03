# frozen_string_literal: true

module Boto
  module CLI
    module Gemfiles
      # Tells whether Gem requirements such as ">= 1.0" and "~> 3.1" share at least one version.
      class VersionRange
        NOT_EQUAL = "!="

        # One end of the range. An exclusive bound leaves its own version out.
        Bound = Data.define(:version, :exclusive)

        def self.satisfiable?(requirements)
          range = new
          requirements.each { range.add(_1) }
          range.satisfiable?
        end

        def initialize
          @lower = nil
          @upper = nil
          @excluded = []
        end

        def add(requirement)
          operator, version = Gem::Requirement.parse(requirement)
          if operator == NOT_EQUAL
            @excluded << version
          else
            lower, upper = bounds(operator, version)
            tighten_lower(lower) if lower
            tighten_upper(upper) if upper
          end
        end

        def satisfiable?
          return true unless @lower && @upper
          return false if @lower.version > @upper.version
          return true if @lower.version < @upper.version

          !(@lower.exclusive || @upper.exclusive || @excluded.include?(@lower.version))
        end

        private

        def bounds(operator, version)
          case operator
          when "=" then [Bound.new(version, false), Bound.new(version, false)]
          when ">=" then [Bound.new(version, false), nil]
          when ">" then [Bound.new(version, true), nil]
          when "<=" then [nil, Bound.new(version, false)]
          when "<" then [nil, Bound.new(version, true)]
          when "~>" then [Bound.new(version, false), Bound.new(version.bump, true)]
          end
        end

        def tighten_lower(bound)
          return if @lower && !raises_lower?(bound)

          @lower = bound
        end

        def tighten_upper(bound)
          return if @upper && !lowers_upper?(bound)

          @upper = bound
        end

        def raises_lower?(bound)
          bound.version > @lower.version || (bound.version == @lower.version && bound.exclusive)
        end

        def lowers_upper?(bound)
          bound.version < @upper.version || (bound.version == @upper.version && bound.exclusive)
        end
      end
    end
  end
end
