# frozen_string_literal: true

class Scheduling::Errors::Conflict < Boto::Error
  STATUS = 409
end
