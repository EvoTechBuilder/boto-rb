# frozen_string_literal: true

require "test_helper"

class ProtocolTest < Minitest::Test
  Protocol = Boto::Web::Protocol

  def envelope(**overrides)
    {
      "v" => 1, "kind" => "action", "view" => "view-token", "path" => [], "changed" => {},
      "action" => "bump", "args" => {}
    }.merge(overrides.transform_keys(&:to_s))
  end

  def test_a_valid_action_envelope_is_parsed
    parsed = Protocol.parse(JSON.generate(envelope))

    assert_equal "bump", parsed["action"]
    assert_equal "view-token", parsed["view"]
  end

  def test_a_block_envelope_needs_its_block_id
    assert_equal "b1",
                 Protocol.parse(JSON.generate(envelope(kind: "block", block: "b1", action: nil, args: nil)))["block"]
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(envelope(kind: "block", action: nil, args: nil))) }
  end

  def test_each_missing_field_is_a_bad_request
    %w[kind view path changed action args].each do |field|
      data = envelope.reject { |key, _| key == field }

      assert_raises(Protocol::BadRequest, field) { Protocol.parse(JSON.generate(data)) }
    end
  end

  def test_a_component_path_needs_the_component_snapshot
    with_path = envelope(path: ["dispatch-badge:0"])

    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(with_path)) }
    assert_equal "c", Protocol.parse(JSON.generate(with_path.merge("component" => "c")))["component"]
  end

  def test_a_path_must_be_an_array_of_strings
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(envelope(path: "cart"))) }
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(envelope(path: [1]))) }
  end

  def test_an_unknown_kind_is_a_bad_request
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(envelope(kind: "delete"))) }
  end

  def test_another_version_is_unsupported
    error = assert_raises(Protocol::UnsupportedVersion) { Protocol.parse(JSON.generate(envelope(v: 2))) }

    assert_equal [400, "unsupported_version"], Boto::Web::Failure.response(error).then { [it[0], it[1]["reason"]] }
  end

  def test_text_that_is_not_an_object_is_a_bad_request
    assert_raises(Protocol::BadRequest) { Protocol.parse("{oops") }
    assert_raises(Protocol::BadRequest) { Protocol.parse("[1, 2]") }
  end

  def test_a_refresh_may_carry_inputs_as_an_object
    refresh = envelope(kind: "refresh", path: ["dispatch-badge:0"], component: "c", inputs: { "count" => "3" })

    assert_equal({ "count" => "3" }, Protocol.parse(JSON.generate(refresh))["inputs"])
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(refresh.merge("inputs" => [1]))) }
  end

  def test_a_mount_needs_a_child_path_and_its_inputs_but_no_component
    mount = envelope(kind: "mount", path: ["dispatch-badge:0"], inputs: { "count" => 1 }, action: nil, args: nil)

    assert_equal "mount", Protocol.parse(JSON.generate(mount))["kind"]
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(mount.reject { it == "inputs" })) }
    assert_raises(Protocol::BadRequest) { Protocol.parse(JSON.generate(mount.merge("path" => []))) }
  end

  def test_the_mounted_envelope_has_the_version_and_the_html
    assert_equal({ "v" => 1, "kind" => "mounted", "html" => "<x></x>" }, Protocol.mounted("<x></x>"))
  end

  def test_the_result_and_the_error_envelopes_have_the_version
    assert_equal 1, Protocol.result(view: "v", states: {}, events: [], blocks: {})["v"]
    assert_equal "invalid_input", Protocol.error(422, "invalid_input", [])["reason"]
  end
end
