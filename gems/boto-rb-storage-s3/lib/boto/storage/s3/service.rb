# frozen_string_literal: true

require "tempfile"

module Boto
  module Storage
    module S3
      # Keeps the bytes in one S3 bucket. Keys arrive already prefixed by the Handle. The client is built on the
      # first use, under a lock, because building it can read credentials over the network.
      class Service < Boto::Storage::Service
        options required: %i[bucket region], optional: %i[endpoint access_key_id secret_access_key]

        CREDENTIAL_KEYS = %i[access_key_id secret_access_key].freeze
        PARTIAL_CREDENTIALS = "storage service %s needs both access_key_id and secret_access_key, or neither"
        NOT_FOUND = "storage key not found: %s"
        TEMP_BASENAME = "boto-storage"
        # Errors that mean the bucket is unusable from here; anything else is a bug and must surface.
        HEALTH_ERRORS = [Aws::Errors::ServiceError, Seahorse::Client::NetworkingError].freeze

        def initialize(name:, client: nil, **)
          super(name: name, **)
          check_credentials!
          @client = client
          @client_lock = Mutex.new
        end

        def write(key, io, content_type:, checksum:)
          client.put_object(bucket: option(:bucket), key:, body: io, content_type:,
                            checksum_sha256: checksum.delete_prefix(Checksum::PREFIX))
          nil
        end

        def open(key)
          file = Tempfile.new(TEMP_BASENAME, binmode: true)
          client.get_object(bucket: option(:bucket), key:, response_target: file)
          file.rewind
          file.unlink # the open descriptor still reads; closing it frees the disk, whoever closes it
          file
        rescue Aws::S3::Errors::NoSuchKey
          discard(file)
          raise NotFound, format(NOT_FOUND, key)
        rescue StandardError
          discard(file)
          raise
        end

        def exist?(key)
          client.head_object(bucket: option(:bucket), key:)
          true
        rescue Aws::S3::Errors::NotFound, Aws::S3::Errors::NoSuchKey
          false
        end

        def delete(key)
          client.delete_object(bucket: option(:bucket), key:)
          true
        end

        # The response headers come from FileServer::Headers, so a presigned URL asks S3 for the same type and
        # disposition the app would serve.
        def signed_url(key, expires_in:, disposition:, filename:, content_type:)
          headers = Boto::Storage::FileServer::Headers.build(grant: { disposition:, filename:, content_type: }, key:)
          Aws::S3::Presigner.new(client: client).presigned_url(
            :get_object, bucket: option(:bucket), key:, expires_in:,
                         response_content_type: headers["content-type"],
                         response_content_disposition: headers["content-disposition"]
          )
        end

        def healthy?
          client.head_bucket(bucket: option(:bucket))
          true
        rescue *HEALTH_ERRORS
          false
        end

        def client
          @client || @client_lock.synchronize { @client ||= Aws::S3::Client.new(**client_options) }
        end

        private

        def region = option(:region)

        def endpoint = option(:endpoint)

        def client_options
          { region:, endpoint:, access_key_id: option(:access_key_id), secret_access_key: option(:secret_access_key) }
            .compact
        end

        # Without the keys the SDK's default chain (IAM role, environment) signs the requests.
        def check_credentials!
          given = CREDENTIAL_KEYS.count { |key| option(key) }
          return if given.zero? || given == CREDENTIAL_KEYS.size

          raise ArgumentError, format(PARTIAL_CREDENTIALS, @name)
        end

        def discard(file)
          file&.close!
        end
      end
    end
  end
end
