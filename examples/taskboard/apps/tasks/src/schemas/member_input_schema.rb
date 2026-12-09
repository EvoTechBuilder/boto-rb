# frozen_string_literal: true

class Tasks::MemberInputSchema < Boto::Schema
  field :email, String, max: 255
end
