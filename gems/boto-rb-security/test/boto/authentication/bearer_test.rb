# frozen_string_literal: true

require "test_helper"

class Boto::Authentication::BearerTest < Minitest::Test
  BEARER = Boto::Authentication::Bearer
  TOKENS = %w[alpha beta].freeze
  PRINCIPAL_KEY = Boto::Plugins::Auth::PRINCIPAL_KEY
  OK_APP = ->(_env) { [200, {}, ["ok"]] }
  FORBIDDEN_APP = ->(_env) { raise "app must not run when auth fails" }

  def test_accepts_token_and_reports_its_index
    assert_equal({ token_index: 1 }, strategy.call(env("Bearer beta")))
    assert_equal({ token_index: 0 }, strategy.call(env("Bearer alpha")))
  end

  def test_principal_is_frozen
    assert_predicate strategy.call(env("Bearer beta")), :frozen?
  end

  def test_rejects_wrong_token
    assert_nil strategy.call(env("Bearer gamma"))
  end

  def test_rejects_missing_header
    assert_nil strategy.call({})
  end

  def test_rejects_other_scheme
    assert_nil strategy.call(env("Basic YWxwaGE6eA=="))
  end

  def test_tokens_can_be_a_lambda
    strategy = BEARER.new(tokens: -> { TOKENS })

    assert_equal({ token_index: 1 }, strategy.call(env("Bearer beta")))
  end

  def test_rejects_empty_token_list
    assert_raises(ArgumentError) { BEARER.new(tokens: []) }
  end

  def test_rejects_tokens_that_are_not_an_array
    assert_raises(ArgumentError) { BEARER.new(tokens: "alpha") }
  end

  def test_mutating_tokens_after_build_does_not_change_authentication
    tokens = [+"alpha"]
    strategy = BEARER.new(tokens: tokens)

    tokens[0].replace("changed")
    tokens << +"beta"

    assert_equal({ token_index: 0 }, strategy.call(env("Bearer alpha")))
    assert_nil strategy.call(env("Bearer changed"))
    assert_nil strategy.call(env("Bearer beta"))
  end

  def test_tokens_from_lambda_are_copied_and_frozen
    tokens = [+"alpha"]
    strategy = BEARER.new(tokens: -> { tokens })
    strategy.load!

    tokens.clear

    assert_equal({ token_index: 0 }, strategy.call(env("Bearer alpha")))
    assert_predicate strategy.instance_variable_get(:@tokens), :frozen?
  end

  def test_lambda_tokens_are_not_read_on_new
    reads = []
    BEARER.new(tokens: lambda {
      reads << :read
      TOKENS
    })

    assert_empty reads
  end

  def test_load_reads_lambda_tokens_once
    reads = []
    strategy = BEARER.new(tokens: lambda {
      reads << :read
      TOKENS
    })

    assert_same strategy, strategy.load!
    strategy.load!

    assert_equal 1, reads.size
  end

  def test_first_call_loads_lambda_tokens_when_not_loaded
    reads = []
    strategy = BEARER.new(tokens: lambda {
      reads << :read
      TOKENS
    })

    assert_equal({ token_index: 1 }, strategy.call(env("Bearer beta")))
    assert_equal 1, reads.size
  end

  def test_lambda_returning_invalid_tokens_raises_on_load
    strategy = BEARER.new(tokens: -> { [] })

    assert_raises(ArgumentError) { strategy.load! }
  end

  def test_challenge_uses_realm
    assert_equal 'Bearer realm="Boto"', strategy.challenge
    assert_equal 'Bearer realm="Api"', strategy(realm: "Api").challenge
  end

  def test_security_scheme
    assert_equal({ "type" => "http", "scheme" => "bearer" }, strategy.security_scheme)
  end

  def test_call_passes_the_token_to_authenticate
    assert_equal({ token_index: 0 }, strategy.call(env("Bearer alpha")))
  end

  def test_call_without_header_returns_nil
    assert_nil strategy.call({})
  end

  def test_subclass_authenticate_receives_the_token_and_its_return_is_the_principal
    scheme = Class.new(BEARER) { def authenticate(token) = { user: token } }
    request = env("Bearer beta")

    status, = plugin(scheme).call(request, OK_APP)

    assert_equal 200, status
    assert_equal({ user: "beta" }, request[PRINCIPAL_KEY])
  end

  def test_subclass_authenticate_returning_nil_answers_401
    scheme = Class.new(BEARER) { def authenticate(_token) = nil }

    status, = plugin(scheme).call(env("Bearer beta"), FORBIDDEN_APP)

    assert_equal 401, status
  end

  def test_subclass_authenticate_does_not_run_without_header
    scheme = Class.new(BEARER) { def authenticate(_token) = raise("must not run without a token") }

    assert_nil scheme.new.call({})
  end

  def test_tokens_are_required_with_the_default_authenticate
    assert_raises(ArgumentError) { BEARER.new }
  end

  def test_tokens_are_optional_when_authenticate_is_overridden
    scheme = Class.new(BEARER) { def authenticate(token) = token }

    assert_equal "beta", scheme.new.call(env("Bearer beta"))
  end

  def test_subclass_option_reaches_configure_and_super_takes_the_scheme_options
    scheme = Class.new(BEARER) do
      private

      def configure(scope:, **)
        @scope = scope
        super(**)
      end
    end

    assert_equal 'Bearer realm="Api"', scheme.new(scope: "orders", tokens: TOKENS, realm: "Api").challenge
    assert_raises(ArgumentError) { scheme.new(scope: "orders", tokens: TOKENS, unknown: 1) }
  end

  private

  def strategy(**)
    BEARER.new(tokens: TOKENS, **)
  end

  def plugin(scheme)
    Boto::Plugins::Auth.new(env_name: "production", strategy: scheme, tokens: TOKENS)
  end

  def env(header)
    { "HTTP_AUTHORIZATION" => header }
  end
end
