# frozen_string_literal: true

require "json"

module Boto
  module WebSocket
    # Turns the text of a client frame into a Message, a Rejection (answered with boto.error) or nil (not a message).
    class Inbound
      Rejection = Data.define(:event, :errors)

      EVENT_KEY = "event"
      DATA_KEY = "data"
      ID_KEY = "id"
      UNDECLARED = [{ param: EVENT_KEY, message: "is not declared" }].freeze
      EMPTY_DATA = {}.freeze

      def initialize(receives)
        @receives = receives
        # The client's name is looked up as a String, so a hostile name never becomes a new Symbol.
        @names = receives.keys.to_h { |name| [name.to_s.freeze, name] }.freeze
      end

      def call(text)
        object = envelope(text)
        return unless object

        name = @names[object[EVENT_KEY]]
        return Rejection.new(object[EVENT_KEY], UNDECLARED) unless name

        message(name, object)
      end

      private

      def envelope(text)
        object = JSON.parse(text)
        object if object.is_a?(Hash) && object[EVENT_KEY].is_a?(String)
      rescue JSON::ParserError
        nil
      end

      def message(name, object)
        data = @receives.fetch(name).coerce(object.fetch(DATA_KEY, EMPTY_DATA))
        Message.new(event: name, data:, id: incoming_id(object))
      rescue Boto::Types::Invalid => e
        Rejection.new(object[EVENT_KEY], Boto::App::RequestInput.body_errors(e.errors))
      end

      def incoming_id(object)
        id = object[ID_KEY]
        id if Message.valid_id?(id)
      end
    end
  end
end
