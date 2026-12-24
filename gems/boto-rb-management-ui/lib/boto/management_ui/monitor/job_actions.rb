# frozen_string_literal: true

module Boto
  module ManagementUi
    module Monitor
      # The rules of the panel's retry and delete requests, shared by both stores. An open request that waited longer
      # than EXPIRES_AFTER is expired: it is never delivered, and the panel says so.
      module JobActions
        ACTIONS = %w[retry delete].freeze
        PENDING = "pending"
        SENT = "sent"
        EXPIRED = "expired"
        OPEN_STATUSES = [PENDING, SENT].freeze
        RESULT_STATUSES = %w[done refused failed].freeze
        # The keys a store hands out for a request.
        VISIBLE = %w[id job_id action user status created_at].freeze
        EXPIRES_AFTER = 300
        MAX_OPEN = 100
        MAX_TAKE = 20
        # The size of the requested_by column.
        MAX_USER = 128

        # The status a request has at now: an open one past its time limit reads as expired.
        def self.status_at(status:, created_at:, now:)
          return EXPIRED if OPEN_STATUSES.include?(status) && created_at < cutoff(now)

          status
        end

        # Open requests created at or after this Time are still live.
        def self.cutoff(now) = now - EXPIRES_AFTER
      end
    end
  end
end
