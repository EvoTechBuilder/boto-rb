# frozen_string_literal: true

require "json"

module Boto
  module Web
    # The v1 envelopes between the browser runtime and the server. Every envelope carries "v": 1.
    #
    # Request (POST <base>/_boto/web), by "kind":
    #   "action"   view, path, component (when path is not empty), changed, action, args, event (when the action
    #              declares it: the DOM event, untrusted)
    #   "refresh"  view, path, component (when path is not empty), changed, inputs (a child's inputs, optional)
    #   "block"    view, path, component (when path is not empty), changed, block (the id, e.g. "b3")
    #   "mount"    view, path (not empty, no component: the snapshot is rendered, not read), changed, inputs
    #              (the child's inputs, required as an object): the browser asks for a child rendered by the server
    #
    # Response:
    #   "result"   view, component (a child only), states (what changed), events, blocks, browser (the commands of an
    #              action, when it queued any: run after the states)
    #   "mounted"  html (the child's element, with its own data-snapshot)
    #   "error"    status, reason, errors (each { path, message }, filled for "invalid_input")
    #   reasons:   invalid_snapshot (400), expired (400), bad_request (400), unknown_action (400),
    #              unsupported_version (400), invalid_input (422)
    #
    # The live channel is not an envelope: its events are named by SSE, and the transport owns them.
    module Protocol
      VERSION = 1
      KINDS = %w[action refresh block mount].freeze

      class BadRequest < Boto::Error::BadRequest; end

      class UnsupportedVersion < BadRequest; end

      module_function

      def parse(json)
        envelope = load_object(json)
        raise UnsupportedVersion, "version #{envelope['v'].inspect} is not #{VERSION}" unless envelope["v"] == VERSION

        check!(envelope)
        envelope
      end

      def result(view:, states:, events:, blocks:, component: nil, browser: [])
        body = { "v" => VERSION, "kind" => "result", "view" => view, "states" => states, "events" => events,
                 "blocks" => blocks }
        body["component"] = component if component
        body["browser"] = browser if browser.any?
        body
      end

      def mounted(html)
        { "v" => VERSION, "kind" => "mounted", "html" => html }
      end

      def error(status, reason, errors = [])
        { "v" => VERSION, "kind" => "error", "status" => status, "reason" => reason, "errors" => errors }
      end

      def load_object(json)
        value = JSON.parse(json)
        raise BadRequest, "envelope is not an object" unless value.is_a?(Hash)

        value
      rescue JSON::ParserError
        raise BadRequest, "envelope is not JSON"
      end

      def check!(envelope)
        raise BadRequest, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(envelope["kind"])
        raise BadRequest, "view must be a string" unless envelope["view"].is_a?(String)
        raise BadRequest, "changed must be an object" unless envelope["changed"].is_a?(Hash)
        raise BadRequest, "inputs must be an object" unless envelope.fetch("inputs", {}).is_a?(Hash)

        check_path!(envelope)
        check_kind!(envelope)
      end

      def check_path!(envelope)
        path = envelope["path"]
        raise BadRequest, "path must be an array of strings" unless path.is_a?(Array) && path.all?(String)
        return unless !path.empty? && envelope["kind"] != "mount" && !envelope["component"].is_a?(String)

        raise BadRequest,
              "component is missing"
      end

      def check_kind!(envelope)
        case envelope["kind"]
        when "action"
          raise BadRequest, "action must be a string" unless envelope["action"].is_a?(String)
          raise BadRequest, "args must be an object" unless envelope["args"].is_a?(Hash)
        when "block"
          raise BadRequest, "block must be a string" unless envelope["block"].is_a?(String)
        when "mount"
          raise BadRequest, "mount needs a child path" if envelope["path"].empty?
          raise BadRequest, "inputs must be an object" unless envelope["inputs"].is_a?(Hash)
        end
      end
    end
  end
end
