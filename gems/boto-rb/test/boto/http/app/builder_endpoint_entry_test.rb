# frozen_string_literal: true

require "test_helper"
require "stringio"

module BuilderEntryShop
  class Ping < Boto::Endpoint
    get "/ping"

    def call = { ok: true }
  end
end

module BuilderEntryOutside
  class Other < Boto::Endpoint
    get "/other"

    def call = { ok: false }
  end
end

class Boto::App::BuilderEndpointEntryTest < Minitest::Test
  def test_answers_the_entry_of_an_endpoint_of_the_app
    found = entry_seen_by_extension(BuilderEntryShop::Ping)

    assert_equal "/ping", found.route
  end

  def test_answers_nil_for_an_endpoint_outside_the_app
    assert_nil entry_seen_by_extension(BuilderEntryOutside::Other)
  end

  private

  # The extension runs at boot, the only time an entry is read; the builder is kept for the assertion.
  def entry_seen_by_extension(endpoint)
    seen = nil
    extension = ->(builder) { seen = builder.endpoint_entry(endpoint) }
    Boto::App.new(namespace: BuilderEntryShop, env_name: "production", error_output: StringIO.new,
                  extensions: [extension])
    seen
  end
end
