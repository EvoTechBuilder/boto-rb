# frozen_string_literal: true

class Tasks::PasswordChangeInputSchema < Boto::Schema
  field :current_password, String, max: 128
  field :new_password, String, max: 128
end
