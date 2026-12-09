# frozen_string_literal: true

module Boto
  class View
    # The element an event fired on (see Event#target): its id, name, tag and data-* attributes.
    EventTarget = Data.define(:id, :name, :tag, :data) do
      def self.from(raw)
        raw = {} unless raw.is_a?(Hash)
        new(id: Web::Untrusted.text(raw["id"]), name: Web::Untrusted.text(raw["name"]), tag: Web::Untrusted.text(raw["tag"]),
            data: Web::Untrusted.data(raw["data"]))
      end
    end

    # The DOM event that fired an action declared as `action def name(event)` (proposal 0058). The browser sends its
    # fields as JSON, so each one is read through Web::Untrusted: a wrong type, or a value too big, is nil.
    Event = Data.define(:type, :value, :checked, :key, :ctrl, :shift, :alt, :meta, :x, :y, :button, :target) do
      def self.from(raw)
        raw = {} unless raw.is_a?(Hash)
        new(type: Web::Untrusted.text(raw["type"]), value: Web::Untrusted.text(raw["value"], max: Web::Untrusted::MAX_VALUE),
            checked: Web::Untrusted.flag(raw["checked"]), key: Web::Untrusted.text(raw["key"]),
            ctrl: Web::Untrusted.flag(raw["ctrl"]), shift: Web::Untrusted.flag(raw["shift"]),
            alt: Web::Untrusted.flag(raw["alt"]), meta: Web::Untrusted.flag(raw["meta"]),
            x: Web::Untrusted.number(raw["x"]), y: Web::Untrusted.number(raw["y"]),
            button: Web::Untrusted.number(raw["button"]), target: EventTarget.from(raw["target"]))
      end
    end
  end
end
