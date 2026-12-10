# frozen_string_literal: true

# Turns the failure of an operation into the error the framework answers as JSON.
module Tickets::Errors::OperationFailure
  def self.raise_for(failure)
    raise error_for(failure)
  end

  def self.error_for(failure)
    case failure.code
    when :not_found then Boto::Error::NotFound.new(failure.message)
    when :closed then Tickets::Errors::Conflict.new(failure.message)
    else Boto::Error::BadRequest.new(failure.message)
    end
  end

  private_class_method :error_for
end
