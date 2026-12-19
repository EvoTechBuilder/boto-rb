# frozen_string_literal: true

require "jwt"

# Keys and JWKS replies for the KeySet tests. The HTTP client is a fake that counts the calls.
module JwksFixtures
  RSA_KEY = OpenSSL::PKey::RSA.new(2048)
  EC_KEY = OpenSSL::PKey::EC.generate("prime256v1")
  JWKS_URL = "https://login.example.com/jwks"
  Reply = Boto::OAuth2::HttpClient::Response
  Clock = Struct.new(:now) do
    def call = now
  end

  class FakeHttp
    attr_accessor :reply, :delay
    attr_reader :calls

    def initialize(reply)
      @reply = reply
      @delay = 0
      @calls = 0
    end

    def get(_url, **)
      @calls += 1
      sleep(delay) if delay.positive?
      reply
    end
  end

  module_function

  def jwks_reply(*keys, status: 200)
    Reply.new(status: status, headers: {}, body: { "keys" => keys })
  end

  def jwk(key, kid, **extra)
    JWT::JWK.new(key, kid: kid).export.transform_keys(&:to_s).merge(extra.transform_keys(&:to_s))
  end
end
