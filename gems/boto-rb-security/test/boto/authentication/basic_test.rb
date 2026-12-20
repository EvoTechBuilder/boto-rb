# frozen_string_literal: true

require "test_helper"

class Boto::Authentication::BasicTest < Minitest::Test
  BASIC = Boto::Authentication::Basic
  CREDENTIALS = { "admin" => "s3cret" }.freeze
  PRINCIPAL_KEY = Boto::Plugins::Auth::PRINCIPAL_KEY
  OK_APP = ->(_env) { [200, {}, ["ok"]] }
  AppWithClientIp = Struct.new(:client_ip)
  FORBIDDEN_APP = ->(_env) { raise "app must not run when auth fails" }

  def test_accepts_matching_credentials
    principal = strategy.call(env(basic_header("admin", "s3cret")))

    assert_equal({ user: "admin" }, principal)
    assert_predicate principal, :frozen?
  end

  def test_rejects_wrong_password
    assert_nil strategy.call(env(basic_header("admin", "wrong")))
  end

  def test_rejects_unknown_user_even_with_dummy_password
    assert_nil strategy.call(env(basic_header("ghost", "any")))
    assert_nil strategy.call(env(basic_header("ghost", BASIC::DUMMY_PASSWORD)))
  end

  def test_rejects_missing_header
    assert_nil strategy.call({})
  end

  def test_rejects_header_that_is_not_base64
    assert_nil strategy.call(env("Basic !!!"))
  end

  def test_rejects_header_without_colon
    assert_nil strategy.call(env("Basic #{['admin'].pack('m0')}"))
  end

  def test_rejects_invalid_utf8_user_without_raising
    assert_nil strategy.call(env("Basic #{["\xff:x".b].pack('m0')}"))
  end

  def test_rejects_other_scheme
    assert_nil strategy.call(env("Bearer s3cret"))
  end

  def test_a_client_with_too_many_wrong_passwords_is_refused_before_authenticate
    strategy = BASIC.new(credentials: CREDENTIALS, max_failures: 2)
    2.times { assert_nil strategy.call(env(basic_header("admin", "wrong"))) }

    error = assert_raises(Boto::Error::TooManyRequests) { strategy.call(env(basic_header("admin", "s3cret"))) }
    assert_operator error.retry_after, :positive?
    assert_equal [429], strategy.error_statuses
  end

  def test_requests_without_credentials_and_right_passwords_do_not_count
    strategy = BASIC.new(credentials: CREDENTIALS, max_failures: 1)
    3.times { assert_nil strategy.call({}) }
    3.times { refute_nil strategy.call(env(basic_header("admin", "s3cret"))) }

    assert_nil strategy.call(env(basic_header("admin", "wrong")))
    assert_raises(Boto::Error::TooManyRequests) { strategy.call(env(basic_header("admin", "s3cret"))) }
  end

  def test_throttle_counts_the_client_by_the_app_rule_after_attach
    strategy = BASIC.new(credentials: CREDENTIALS, max_failures: 1)
    strategy.attach(AppWithClientIp.new(Boto::ClientIp.new(trusted_proxies: [])))
    assert_nil strategy.call(env(basic_header("admin", "wrong"), "REMOTE_ADDR" => "10.0.0.5",
                                                                 "HTTP_X_FORWARDED_FOR" => "198.51.100.1"))

    assert_raises(Boto::Error::TooManyRequests) do
      strategy.call(env(basic_header("admin", "s3cret"), "REMOTE_ADDR" => "10.0.0.5",
                                                         "HTTP_X_FORWARDED_FOR" => "198.51.100.2"))
    end
  end

  def test_throttle_trusts_the_private_networks_before_attach
    strategy = BASIC.new(credentials: CREDENTIALS, max_failures: 1)
    assert_nil strategy.call(env(basic_header("admin", "wrong"), "REMOTE_ADDR" => "10.0.0.5",
                                                                 "HTTP_X_FORWARDED_FOR" => "198.51.100.1"))

    refute_nil strategy.call(env(basic_header("admin", "s3cret"), "REMOTE_ADDR" => "10.0.0.5",
                                                                  "HTTP_X_FORWARDED_FOR" => "198.51.100.2"))
  end

  def test_max_failures_false_turns_the_limit_off
    strategy = BASIC.new(credentials: CREDENTIALS, max_failures: false)
    20.times { assert_nil strategy.call(env(basic_header("admin", "wrong"))) }

    assert_empty strategy.error_statuses
  end

  def test_max_failures_must_be_a_positive_integer_or_false
    [0, -1, "10", nil, true].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { BASIC.new(credentials: CREDENTIALS, max_failures: bad) }
    end
  end

  def test_credentials_can_be_a_lambda
    strategy = BASIC.new(credentials: -> { CREDENTIALS })

    assert_equal({ user: "admin" }, strategy.call(env(basic_header("admin", "s3cret"))))
  end

  def test_rejects_empty_credentials
    assert_raises(ArgumentError) { BASIC.new(credentials: {}) }
  end

  def test_rejects_empty_password
    assert_raises(ArgumentError) { BASIC.new(credentials: { "admin" => "" }) }
  end

  def test_mutating_credentials_after_build_does_not_change_authentication
    credentials = { "admin" => +"s3cret" }
    strategy = BASIC.new(credentials: credentials)

    credentials["admin"].replace("changed")
    credentials["ghost"] = +"any"

    assert_equal({ user: "admin" }, strategy.call(env(basic_header("admin", "s3cret"))))
    assert_nil strategy.call(env(basic_header("admin", "changed")))
    assert_nil strategy.call(env(basic_header("ghost", "any")))
  end

  def test_credentials_from_lambda_are_copied_and_frozen
    credentials = { "admin" => +"s3cret" }
    strategy = BASIC.new(credentials: -> { credentials })
    strategy.load!

    credentials["admin"].replace("changed")

    assert_equal({ user: "admin" }, strategy.call(env(basic_header("admin", "s3cret"))))
    assert_predicate strategy.instance_variable_get(:@credentials), :frozen?
  end

  def test_lambda_credentials_are_not_read_on_new
    reads = []
    BASIC.new(credentials: lambda {
      reads << :read
      CREDENTIALS
    })

    assert_empty reads
  end

  def test_load_reads_lambda_credentials_once
    reads = []
    strategy = BASIC.new(credentials: lambda {
      reads << :read
      CREDENTIALS
    })

    assert_same strategy, strategy.load!
    strategy.load!

    assert_equal 1, reads.size
  end

  def test_first_call_loads_lambda_credentials_when_not_loaded
    reads = []
    strategy = BASIC.new(credentials: lambda {
      reads << :read
      CREDENTIALS
    })

    assert_equal({ user: "admin" }, strategy.call(env(basic_header("admin", "s3cret"))))
    assert_equal 1, reads.size
  end

  def test_lambda_returning_invalid_credentials_raises_on_load
    strategy = BASIC.new(credentials: -> { {} })

    assert_raises(ArgumentError) { strategy.load! }
  end

  def test_challenge_uses_realm
    assert_equal 'Basic realm="Boto"', strategy.challenge
    assert_equal 'Basic realm="Admin"', strategy(realm: "Admin").challenge
  end

  def test_security_scheme
    assert_equal({ "type" => "http", "scheme" => "basic" }, strategy.security_scheme)
  end

  def test_call_passes_user_and_password_to_authenticate
    assert_equal({ user: "admin" }, strategy.call(env(basic_header("admin", "s3cret"))))
  end

  def test_call_without_header_returns_nil
    assert_nil strategy.call({})
  end

  def test_subclass_authenticate_receives_user_and_password_and_its_return_is_the_principal
    scheme = Class.new(BASIC) { def authenticate(user, password) = { name: user, size: password.size } }
    request = env(basic_header("admin", "s3cret"))

    status, = plugin(scheme).call(request, OK_APP)

    assert_equal 200, status
    assert_equal({ name: "admin", size: 6 }, request[PRINCIPAL_KEY])
  end

  def test_subclass_authenticate_returning_nil_answers_401
    scheme = Class.new(BASIC) { def authenticate(_user, _password) = nil }

    status, = plugin(scheme).call(env(basic_header("admin", "s3cret")), FORBIDDEN_APP)

    assert_equal 401, status
  end

  def test_subclass_authenticate_does_not_run_without_header
    scheme = Class.new(BASIC) { def authenticate(_user, _password) = raise("must not run without credentials") }

    assert_nil scheme.new.call({})
  end

  def test_credentials_are_required_with_the_default_authenticate
    assert_raises(ArgumentError) { BASIC.new }
  end

  def test_credentials_are_optional_when_authenticate_is_overridden
    scheme = Class.new(BASIC) { def authenticate(user, _password) = user }

    assert_equal "admin", scheme.new.call(env(basic_header("admin", "s3cret")))
  end

  def test_subclass_option_reaches_configure_and_super_takes_the_scheme_options
    scheme = Class.new(BASIC) do
      private

      def configure(scope:, **)
        @scope = scope
        super(**)
      end
    end

    assert_equal 'Basic realm="Admin"', scheme.new(scope: "panel", credentials: CREDENTIALS, realm: "Admin").challenge
    assert_raises(ArgumentError) { scheme.new(scope: "panel", credentials: CREDENTIALS, unknown: 1) }
  end

  private

  def strategy(**)
    BASIC.new(credentials: CREDENTIALS, **)
  end

  def plugin(scheme)
    Boto::Plugins::Auth.new(env_name: "production", strategy: scheme, credentials: CREDENTIALS)
  end

  def env(header, extra = {})
    { "HTTP_AUTHORIZATION" => header, **extra }
  end

  def basic_header(user, password)
    "Basic #{["#{user}:#{password}"].pack('m0')}"
  end
end
