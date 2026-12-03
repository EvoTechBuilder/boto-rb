# frozen_string_literal: true

require "ipaddr"

module Boto
  # The client IP of a Rack request. X-Forwarded-For only counts when the direct peer (REMOTE_ADDR) is a trusted proxy.
  class ClientIp
    # Loopback, private and link-local ranges: the usual place of an ingress or a load balancer inside the network.
    PRIVATE_NETWORKS = %w[127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 ::1/128 fc00::/7
                          fe80::/10].map { IPAddr.new(_1) }.freeze

    # True for an address in PRIVATE_NETWORKS; false for a public one or one that does not parse.
    def self.private?(address)
      ip = IPAddr.new(address.to_s.strip)
      PRIVATE_NETWORKS.any? { |network| network.include?(ip) }
    rescue IPAddr::Error
      false
    end

    def initialize(trusted_proxies: [])
      @trusted_proxies = parse_proxies(trusted_proxies)
    end

    def call(env)
      remote = env["REMOTE_ADDR"]
      forwarded = env["HTTP_X_FORWARDED_FOR"]
      return remote unless forwarded && trusted?(remote)

      forwarded_client(forwarded.split(","), remote)
    end

    private

    def parse_proxies(entries)
      raise ArgumentError, "trusted_proxies must be an Array" unless entries.is_a?(Array)

      entries.map { |entry| entry.is_a?(IPAddr) ? entry : IPAddr.new(entry) }
    end

    # The rightmost hop that is not a trusted proxy is the client; falls back to the leftmost hop.
    def forwarded_client(raw_hops, remote)
      hops = raw_hops.map(&:strip)
      hops.reverse_each.find { |hop| !trusted?(hop) } || hops.first || remote
    end

    def trusted?(address)
      ip = parse_ip(address)
      !ip.nil? && @trusted_proxies.any? { |proxy| proxy.include?(ip) }
    end

    def parse_ip(address)
      IPAddr.new(address.to_s)
    rescue IPAddr::Error
      nil
    end
  end
end
