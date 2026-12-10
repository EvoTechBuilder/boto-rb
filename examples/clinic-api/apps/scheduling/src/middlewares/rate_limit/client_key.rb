# frozen_string_literal: true

# One rate limit per partner key. Requests without a partner (the demo, the admin login and the admin routes) fall
# back to the client IP, so an anonymous caller cannot share a bucket with a partner.
# shortcut: the key digest identifies the partner, not partner_id: SQLite reuses the ids of rolled-back rows (tests).
class Scheduling::Middlewares::RateLimit::ClientKey
  def initialize(client_ip: Boto::ClientIp.new)
    @client_ip = client_ip
  end

  def call(env)
    digest = env[Boto::Endpoint::PRINCIPAL_KEY]&.fetch(:key_digest, nil)
    return "partner:#{digest}" if digest

    "ip:#{@client_ip.call(env)}"
  end
end
