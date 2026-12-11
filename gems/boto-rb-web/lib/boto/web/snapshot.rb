# frozen_string_literal: true

require "json"

module Boto
  module Web
    # A component's state as a signed token: the browser keeps it, and the server trusts only what the signature proves.
    class Snapshot
      class Error < StandardError; end
      class Invalid < Error; end
      class Expired < Error; end
      class ReadonlyViolation < Error; end

      class InvalidInput < Error
        attr_reader :errors

        def initialize(errors)
          @errors = errors.freeze
          super(errors.map { |error| "#{error[:path]}: #{error[:message]}" }.join("; "))
        end
      end

      # The snapshot of a project: its key comes from the env, then its credentials (or the development fallback);
      # its lifetime from app.web.
      def self.build(env:, environment:, ttl:, credentials: nil, clock: -> { Time.now })
        key = SecretKey.subkey(:snapshot, secret: SecretKey.secret(env:, environment:, credentials:))
        new(key:, ttl:, clock:)
      end

      def initialize(key:, ttl:, clock: -> { Time.now })
        @key = key
        @ttl = ttl
        @clock = clock
      end

      def dump(instance)
        json = JSON.generate(
          "c" => instance.class.name,
          "i" => Inputs.dump(instance),
          "s" => dump_values(instance, instance.class.definition.states.values),
          "t" => @clock.call.to_i
        )
        Token.encode(json, Token.sign(json, @key))
      end

      # component: refuses a snapshot of another class; inputs: a child's refresh, coerced by the input types;
      # invoker: the request's, so a cookie state the browser changed is written on this request's response.
      def load(token, component: nil, changed: {}, inputs: {}, invoker: nil)
        payload = parse(Token.verify(token, @key))
        klass = component_class(payload["c"])
        check_component!(klass, component)
        check_expiry!(payload["t"])
        instance = rebuild(klass, payload, inputs, invoker)
        Changes.apply(instance, changed)
        instance.clear_changes!
        instance
      end

      private

      def dump_values(instance, items)
        items.to_h do |item|
          value = instance.public_send(item.name)
          [item.name.to_s, value.nil? ? nil : item.type.dump(value)]
        end
      end

      def parse(json)
        payload = JSON.parse(json)
        raise Invalid, "payload is not an object" unless payload.is_a?(Hash)

        payload
      rescue JSON::ParserError
        raise Invalid, "payload is not JSON"
      end

      def component_class(name)
        klass = Object.const_get(name.to_s)
        return klass if klass.is_a?(Class) && klass < Boto::Component

        raise Invalid, "#{name} is not a component"
      rescue NameError
        raise Invalid, "#{name} is not a component"
      end

      def check_component!(klass, expected)
        return if expected.nil? || klass == expected

        raise Invalid, "snapshot is from another component"
      end

      def check_expiry!(issued_at)
        raise Expired, "snapshot expired" if @clock.call.to_i - issued_at > @ttl
      end

      # Builds the instance without mount: the dumped values are the truth, not a fresh render.
      # A model given with the inputs goes to the states: it is the child's state, not one of its inputs.
      def rebuild(klass, payload, inputs, invoker)
        given = Inputs.coerce(klass, inputs)
        states = restored_states(klass, payload)
        model = klass.definition.model_name
        states = states.merge(model => given.delete(model)) if model && given.key?(model)
        klass.new(restored_inputs(klass, payload).merge(given), states, invoker:)
      rescue KeyError, Boto::Types::Invalid => e
        raise Invalid, e.message
      end

      def restored_inputs(klass, payload) = Inputs.restore(klass, payload.fetch("i"))

      def restored_states(klass, payload)
        dumped = payload.fetch("s")
        states = {}
        klass.definition.states.each_value { |state| states[state.name] = dumped.fetch(state.name.to_s) }
        states
      end
    end
  end
end
