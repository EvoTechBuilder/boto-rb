# frozen_string_literal: true

module Boto
  module Plugins
    class Sessions
      # Pure rules for the session cookie's issued_at and for when an idle cookie is rewritten.
      module Lifetime
        module_function

        # A session that started empty, or lost every pair it had, is a new login: it gets now.
        def issued_at_for(original, session, issued_at, now)
          return now if issued_at.nil? || original.empty?
          return now if original.none? { |key, value| session[key] == value }

          issued_at
        end

        # The cookie was written at expires_at - expire_after; it is rewritten once half of that span has passed.
        def refresh_due?(expires_at, expire_after, now)
          return false if expires_at.nil? || expire_after.nil?

          now >= expires_at - expire_after + (expire_after / 2)
        end
      end
    end
  end
end
