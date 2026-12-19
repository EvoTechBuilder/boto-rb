# frozen_string_literal: true

module Boto
  module Oidc
    # Tells whether a token's iss is the issuer the app expects: a fixed String, or a template whose
    # {tenantid} is the tid claim of the same token (Entra multi-tenant).
    class IssuerCheck
      TENANT_PLACEHOLDER = "{tenantid}"
      TENANT_CLAIM = "tid"
      TENANT_ID = /\A[\w.-]+\z/
      ANY_TENANT = :any

      # tenants: nil or :any accepts every valid tid; a list limits the tids the template accepts.
      def initialize(issuer: nil, issuer_template: nil, tenants: nil)
        raise ArgumentError, "use issuer or issuer_template, not both" if issuer && issuer_template
        raise ArgumentError, "issuer or issuer_template is required" if issuer.nil? && issuer_template.nil?

        issuer ? configure_fixed(issuer, tenants) : configure_template(issuer_template, tenants)
        freeze
      end

      def match?(iss, claims)
        return false unless iss.is_a?(String)
        return iss == @issuer if @issuer

        tenant = claims[TENANT_CLAIM]
        tenant_allowed?(tenant) && template_match?(iss, tenant)
      end

      private

      def configure_fixed(issuer, tenants)
        raise ArgumentError, "issuer must be a non-empty String" unless non_empty_string?(issuer)
        raise ArgumentError, "tenants only applies to issuer_template" unless tenants.nil?

        @issuer = issuer.dup.freeze
      end

      def configure_template(template, tenants)
        parts = template_parts(template)
        @prefix, @suffix = parts
        @tenants = tenant_list(tenants)
      end

      def template_parts(template)
        raise ArgumentError, "issuer_template must be a String" unless template.is_a?(String)

        parts = template.split(TENANT_PLACEHOLDER, -1)
        raise ArgumentError, "issuer_template must include #{TENANT_PLACEHOLDER} exactly once" unless parts.size == 2

        parts.map(&:freeze)
      end

      def tenant_list(tenants)
        return if tenants.nil? || tenants == ANY_TENANT
        raise ArgumentError, "tenants must be :any or a non-empty list of tenant ids" unless valid_tenants?(tenants)

        tenants.to_set.freeze
      end

      def valid_tenants?(tenants)
        tenants.is_a?(Array) && !tenants.empty? && tenants.all? { |tenant| tenant_id?(tenant) }
      end

      def tenant_allowed?(tenant)
        return false unless tenant_id?(tenant)

        @tenants.nil? || @tenants.include?(tenant)
      end

      # The iss must be exactly the template with this tid: a length check first rules out overlaps.
      def template_match?(iss, tenant)
        iss.length == @prefix.length + tenant.length + @suffix.length &&
          iss.start_with?(@prefix) && iss.end_with?(@suffix) &&
          iss[@prefix.length, tenant.length] == tenant
      end

      def tenant_id?(value)
        value.is_a?(String) && TENANT_ID.match?(value)
      end

      def non_empty_string?(value)
        value.is_a?(String) && !value.empty?
      end
    end
  end
end
