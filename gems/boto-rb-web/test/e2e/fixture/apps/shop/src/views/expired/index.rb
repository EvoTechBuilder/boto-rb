# frozen_string_literal: true

module Shop
  module Views
    module Expired
      # The action raises 401 as a session reader does when the login has expired.
      class Index < Boto::View
        action def bump
          raise Boto::Error::Unauthorized
        end
      end
    end
  end
end
