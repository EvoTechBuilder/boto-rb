# frozen_string_literal: true

module Boto
  module Storage
    module S3
      # Cloudflare R2 speaks the S3 API at the endpoint of the account, always with the region "auto".
      class R2Service < Service
        options required: %i[bucket account_id access_key_id secret_access_key]

        REGION = "auto"
        ENDPOINT = "https://%<account_id>s.r2.cloudflarestorage.com"

        private

        def region = REGION

        def endpoint = format(ENDPOINT, account_id: option(:account_id))

        # The account endpoint is documented with the bucket in the path, not in the host.
        def client_options = super.merge(force_path_style: true)
      end
    end
  end
end
