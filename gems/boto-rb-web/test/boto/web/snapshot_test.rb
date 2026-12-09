# frozen_string_literal: true

require "test_helper"

class SnapshotTestItem < Boto::Schema
  field :id, Integer
  field :name, String
  field :price, BigDecimal
end

class SnapshotTestCart < Boto::Component
  input :customer_id, Integer

  state :items, [SnapshotTestItem], default: []
  state :discount, BigDecimal, default: 0
  state :note, String, required: false
  state :code, String, default: "ABC", readonly: true

  class << self
    attr_accessor :mounts
  end
  self.mounts = 0

  def mount
    self.class.mounts += 1
  end
end

class SnapshotTestEndpoint < Boto::Endpoint
  get "/snapshot/:id"
  param :id, Integer
end

class SnapshotTestView < Boto::View
  self.endpoint = SnapshotTestEndpoint
end

class SnapshotTest < Minitest::Test
  SECRET = "0123456789abcdef0123456789abcdef-secret"
  KEY = Boto::Web::SecretKey.subkey(:snapshot, secret: SECRET)
  TTL = 12 * 3600

  def setup
    SnapshotTestCart.mounts = 0
    @now = 1_700_000_000
    @snapshot = Boto::Web::Snapshot.new(key: KEY, ttl: TTL, clock: -> { Time.at(@now) })
  end

  def cart
    item = SnapshotTestItem.coerce(id: 1, name: "pen", price: "10.5")
    SnapshotTestCart.new({ customer_id: 3 }, { items: [item], discount: BigDecimal("10.5"), note: "oi" })
  end

  def token_for(instance = cart) = @snapshot.dump(instance)

  def test_round_trip_restores_class_and_values_without_mount
    loaded = @snapshot.load(token_for)

    assert_instance_of SnapshotTestCart, loaded
    assert_equal 3, loaded.customer_id
    assert_equal BigDecimal("10.5"), loaded.discount
    assert_equal "oi", loaded.note
    assert_equal "pen", loaded.items.first.name
    assert_equal BigDecimal("10.5"), loaded.items.first.price
    assert_equal 0, SnapshotTestCart.mounts
  end

  def test_round_trip_keeps_a_nil_state_nil
    loaded = @snapshot.load(token_for(SnapshotTestCart.new({ customer_id: 1 }, {})))

    assert_nil loaded.note
    assert_empty loaded.items
  end

  def test_round_trip_of_a_view
    view = SnapshotTestView.new({ id: 7 }, {})
    loaded = @snapshot.load(token_for(view))

    assert_instance_of SnapshotTestView, loaded
    assert_equal 7, loaded.id
  end

  def test_tampered_payload_is_invalid
    payload, signature = token_for.split(".")
    tampered = "#{swap_char(payload, 5)}.#{signature}"

    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load(tampered) }
  end

  def test_tampered_signature_is_invalid
    payload, signature = token_for.split(".")
    tampered = "#{payload}.#{swap_char(signature, 10)}"

    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load(tampered) }
  end

  def test_malformed_token_is_invalid
    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load("") }
    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load("abc") }
    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load("a.b.c") }
  end

  def test_token_signed_with_another_key_is_invalid
    other = Boto::Web::SecretKey.subkey(:sessions, secret: SECRET)
    token = Boto::Web::Snapshot.new(key: other, ttl: TTL, clock: -> { Time.at(@now) }).dump(cart)

    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load(token) }
  end

  def test_signed_payload_of_a_non_component_is_invalid
    forged = forge({ "c" => "String", "i" => {}, "s" => {}, "t" => @now })

    assert_raises(Boto::Web::Snapshot::Invalid) { @snapshot.load(forged) }
  end

  def test_expired_token_raises_expired_and_not_invalid
    token = token_for
    @now += TTL + 1
    error = assert_raises(Boto::Web::Snapshot::Expired) { @snapshot.load(token) }

    refute_kind_of Boto::Web::Snapshot::Invalid, error
  end

  def test_token_is_valid_right_up_to_the_ttl
    token = token_for
    @now += TTL

    assert_instance_of SnapshotTestCart, @snapshot.load(token)
  end

  def test_snapshot_of_another_component_is_refused_when_the_component_is_expected
    error = assert_raises(Boto::Web::Snapshot::Invalid) do
      @snapshot.load(token_for(SnapshotTestView.new({ id: 7 }, {})), component: SnapshotTestCart)
    end

    assert_equal "snapshot is from another component", error.message
  end

  def test_snapshot_of_the_expected_component_loads
    assert_instance_of SnapshotTestCart, @snapshot.load(token_for, component: SnapshotTestCart)
  end

  def test_changed_state_is_applied_and_is_not_a_pending_change
    loaded = @snapshot.load(token_for, changed: { "note" => "novo" })

    assert_equal "novo", loaded.note
    assert_empty loaded.changed_states
  end

  def test_changed_accepts_symbol_names
    loaded = @snapshot.load(token_for, changed: { note: "novo" })

    assert_equal "novo", loaded.note
  end

  def test_changed_readonly_state_raises_readonly_violation
    assert_raises(Boto::Web::Snapshot::ReadonlyViolation) do
      @snapshot.load(token_for, changed: { "code" => "XYZ" })
    end
  end

  def test_changed_collects_invalid_values_and_unknown_names
    error = assert_raises(Boto::Web::Snapshot::InvalidInput) do
      @snapshot.load(token_for, changed: { "discount" => "abc", "nome_inexistente" => 1 })
    end

    assert_equal %w[discount nome_inexistente], error.errors.map { _1[:path] }
    assert_equal "is not a state", error.errors.last[:message]
  end

  def test_changed_nested_error_carries_the_index_path
    error = assert_raises(Boto::Web::Snapshot::InvalidInput) do
      @snapshot.load(token_for, changed: { "items" => [{ "id" => 1, "name" => "x", "price" => "abc" }] })
    end

    assert_equal ["items[0].price"], error.errors.map { _1[:path] }
  end

  def test_refresh_inputs_are_coerced_by_the_input_types
    loaded = @snapshot.load(token_for, inputs: { "customer_id" => "7" })

    assert_equal 7, loaded.customer_id
    assert_equal "pen", loaded.items.first.name
  end

  def test_refresh_input_with_symbol_name_is_accepted
    assert_equal 9, @snapshot.load(token_for, inputs: { customer_id: 9 }).customer_id
  end

  def test_invalid_refresh_input_raises_invalid_input
    error = assert_raises(Boto::Web::Snapshot::InvalidInput) do
      @snapshot.load(token_for, inputs: { "customer_id" => "abc" })
    end

    assert_equal ["customer_id"], error.errors.map { _1[:path] }
  end

  def test_refresh_with_an_unknown_input_raises_invalid_input
    error = assert_raises(Boto::Web::Snapshot::InvalidInput) do
      @snapshot.load(token_for, inputs: { "nome_inexistente" => 1 })
    end

    assert_equal "is not an input", error.errors.first[:message]
  end

  def test_refresh_inputs_do_not_change_the_states
    loaded = @snapshot.load(token_for, inputs: { "customer_id" => "7" })

    assert_empty loaded.changed_states
    assert_equal "oi", loaded.note
  end

  def test_build_in_production_without_a_key_raises
    assert_raises(Boto::Web::SecretKey::Missing) do
      Boto::Web::Snapshot.build(env: {}, environment: "production", ttl: TTL)
    end
  end

  def test_build_in_development_without_a_key_round_trips
    snapshot = Boto::Web::Snapshot.build(env: {}, environment: "development", ttl: TTL, clock: -> { Time.at(@now) })

    assert_instance_of SnapshotTestCart, snapshot.load(snapshot.dump(cart))
  end

  def test_build_uses_the_key_from_the_env
    token = Boto::Web::Snapshot.build(env: { "BOTO_SECRET_KEY" => SECRET }, environment: "production", ttl: TTL,
                                      clock: -> { Time.at(@now) }).dump(cart)

    assert_instance_of SnapshotTestCart, @snapshot.load(token)
  end

  def test_build_takes_the_key_from_the_project_credentials_in_production
    credentials = Boto::Credentials.new({ secret_key: SECRET }, project: "loja")
    snapshot = Boto::Web::Snapshot.build(env: {}, environment: "production", ttl: TTL, credentials: credentials,
                                         clock: -> { Time.at(@now) })

    assert_instance_of SnapshotTestCart, snapshot.load(snapshot.dump(cart))
  end

  def test_custom_snapshot_ttl_expires_the_token_at_its_own_limit
    snapshot = Boto::Web::Snapshot.build(env: { "BOTO_SECRET_KEY" => SECRET }, environment: "production", ttl: 60,
                                         clock: -> { Time.at(@now) })
    token = snapshot.dump(cart)
    @now += 61

    assert_raises(Boto::Web::Snapshot::Expired) { snapshot.load(token) }
  end

  def test_snapshot_ttl_from_app_web_is_the_lifetime
    config = Boto::Configuration.new(env_name: "production")
    config.web(snapshot_ttl: 60)
    ttl = Boto::Web::Settings.from(config).snapshot_ttl
    snapshot = Boto::Web::Snapshot.build(env: { "BOTO_SECRET_KEY" => SECRET }, environment: "production", ttl: ttl,
                                         clock: -> { Time.at(@now) })
    token = snapshot.dump(cart)
    @now += 60

    assert_instance_of SnapshotTestCart, snapshot.load(token)
    @now += 1

    assert_raises(Boto::Web::Snapshot::Expired) { snapshot.load(token) }
  end

  private

  def swap_char(text, index)
    replaced = text[index] == "A" ? "B" : "A"
    text.dup.tap { |copy| copy[index] = replaced }
  end

  def forge(payload)
    json = JSON.generate(payload)
    Boto::Web::Snapshot::Token.encode(json, Boto::Web::Snapshot::Token.sign(json, KEY))
  end
end
