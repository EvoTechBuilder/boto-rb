# frozen_string_literal: true

require "test_helper"

class Boto::Authentication::ApiKeyTest < Minitest::Test
  API_KEY = Boto::Authentication::ApiKey
  KEYS = { "ci" => "k1", "web" => "k2" }.freeze
  PRINCIPAL_KEY = Boto::Plugins::Auth::PRINCIPAL_KEY
  OK_APP = ->(_env) { [200, {}, ["ok"]] }
  FORBIDDEN_APP = ->(_env) { raise "app must not run when auth fails" }

  def test_accepts_key_from_default_header
    assert_equal({ key_id: "web" }, strategy.call({ "HTTP_X_API_KEY" => "k2" }))
  end

  def test_accepts_key_from_custom_header
    strategy = API_KEY.new(keys: KEYS, header: "X-Client-Token")

    assert_equal({ key_id: "ci" }, strategy.call({ "HTTP_X_CLIENT_TOKEN" => "k1" }))
  end

  def test_custom_header_does_not_accept_default_header
    strategy = API_KEY.new(keys: KEYS, header: "X-Client-Token")

    assert_nil strategy.call({ "HTTP_X_API_KEY" => "k1" })
  end

  def test_rejects_wrong_key
    assert_nil strategy.call({ "HTTP_X_API_KEY" => "nope" })
  end

  def test_rejects_missing_header
    assert_nil strategy.call({})
  end

  def test_keys_can_be_a_lambda
    strategy = API_KEY.new(keys: -> { KEYS })

    assert_equal({ key_id: "ci" }, strategy.call({ "HTTP_X_API_KEY" => "k1" }))
  end

  def test_rejects_empty_keys
    assert_raises(ArgumentError) { API_KEY.new(keys: {}) }
  end

  def test_rejects_empty_header_name
    assert_raises(ArgumentError) { API_KEY.new(keys: KEYS, header: "") }
  end

  def test_mutating_keys_after_build_does_not_change_authentication
    keys = { "ci" => +"k1" }
    strategy = API_KEY.new(keys: keys)

    keys["ci"].replace("changed")
    keys["web"] = +"k2"
    keys.delete("ci")

    assert_equal({ key_id: "ci" }, strategy.call({ "HTTP_X_API_KEY" => "k1" }))
    assert_nil strategy.call({ "HTTP_X_API_KEY" => "changed" })
    assert_nil strategy.call({ "HTTP_X_API_KEY" => "k2" })
  end

  def test_keys_from_lambda_are_copied_and_frozen
    keys = { "ci" => +"k1" }
    strategy = API_KEY.new(keys: -> { keys })
    strategy.load!

    keys["ci"].replace("changed")

    assert_equal({ key_id: "ci" }, strategy.call({ "HTTP_X_API_KEY" => "k1" }))
    assert_predicate strategy.instance_variable_get(:@keys), :frozen?
  end

  def test_lambda_keys_are_not_read_on_new
    reads = []
    API_KEY.new(keys: lambda {
      reads << :read
      KEYS
    })

    assert_empty reads
  end

  def test_load_reads_lambda_keys_once
    reads = []
    strategy = API_KEY.new(keys: lambda {
      reads << :read
      KEYS
    })

    assert_same strategy, strategy.load!
    strategy.load!

    assert_equal 1, reads.size
  end

  def test_first_call_loads_lambda_keys_when_not_loaded
    reads = []
    strategy = API_KEY.new(keys: lambda {
      reads << :read
      KEYS
    })

    assert_equal({ key_id: "ci" }, strategy.call({ "HTTP_X_API_KEY" => "k1" }))
    assert_equal 1, reads.size
  end

  def test_lambda_returning_invalid_keys_raises_on_load
    strategy = API_KEY.new(keys: -> { {} })

    assert_raises(ArgumentError) { strategy.load! }
  end

  def test_challenge
    assert_equal 'API-Key header="X-API-Key"', strategy.challenge
  end

  def test_security_scheme
    assert_equal({ "type" => "apiKey", "in" => "header", "name" => "X-API-Key" }, strategy.security_scheme)
    assert_equal(
      { "type" => "apiKey", "in" => "header", "name" => "X-Client-Token" },
      API_KEY.new(keys: KEYS, header: "X-Client-Token").security_scheme
    )
  end

  def test_call_passes_the_key_to_authenticate
    assert_equal({ key_id: "web" }, strategy.call({ "HTTP_X_API_KEY" => "k2" }))
  end

  def test_call_without_header_returns_nil
    assert_nil strategy.call({})
  end

  def test_subclass_authenticate_receives_the_key_and_its_return_is_the_principal
    scheme = Class.new(API_KEY) { def authenticate(key) = { partner: key } }
    request = { "HTTP_X_API_KEY" => "k1" }

    status, = plugin(scheme).call(request, OK_APP)

    assert_equal 200, status
    assert_equal({ partner: "k1" }, request[PRINCIPAL_KEY])
  end

  def test_subclass_authenticate_returning_nil_answers_401
    scheme = Class.new(API_KEY) { def authenticate(_key) = nil }

    status, = plugin(scheme).call({ "HTTP_X_API_KEY" => "k1" }, FORBIDDEN_APP)

    assert_equal 401, status
  end

  def test_subclass_authenticate_does_not_run_without_header
    scheme = Class.new(API_KEY) { def authenticate(_key) = raise("must not run without a key") }

    assert_nil scheme.new.call({})
  end

  def test_keys_are_required_with_the_default_authenticate
    assert_raises(ArgumentError) { API_KEY.new }
  end

  def test_keys_are_optional_when_authenticate_is_overridden
    scheme = Class.new(API_KEY) { def authenticate(key) = key }

    assert_equal "k1", scheme.new(header: "X-Client-Token").call({ "HTTP_X_CLIENT_TOKEN" => "k1" })
  end

  def test_subclass_option_reaches_configure_and_super_takes_the_scheme_options
    scheme = Class.new(API_KEY) do
      private

      def configure(scope:, **)
        @scope = scope
        super(**)
      end
    end

    challenge = scheme.new(scope: "ci", keys: KEYS, header: "X-Client-Token").challenge

    assert_equal 'API-Key header="X-Client-Token"', challenge
    assert_raises(ArgumentError) { scheme.new(scope: "ci", keys: KEYS, unknown: 1) }
  end

  private

  def strategy
    API_KEY.new(keys: KEYS)
  end

  def plugin(scheme)
    Boto::Plugins::Auth.new(env_name: "production", strategy: scheme, keys: KEYS)
  end
end
