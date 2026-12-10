# frozen_string_literal: true

# Maps the failure codes of the booking operations to the HTTP errors the endpoints answer with.
class Scheduling::Errors::BookingFailure
  def self.raise_for(failure)
    raise error_for(failure)
  end

  def self.error_for(failure)
    case failure.code
    when :doctor_not_found, :appointment_not_found then Boto::Error::NotFound.new(failure.message)
    when :conflict then Scheduling::Errors::Conflict.new(failure.message)
    when :not_a_slot then Boto::Error::Unprocessable.new([{ param: "starts_at", message: failure.message }])
    else raise ArgumentError, "unmapped booking failure #{failure.code.inspect}"
    end
  end

  private_class_method :error_for
end
