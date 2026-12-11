# frozen_string_literal: true

module Boto
  class View
    # The submit and reset of a form (see View.form): the form's fields are the view's states, so the endpoint gets
    # them as its body, and a 422 goes back to the fields and the messages it names.
    module FormSubmission
      UNPROCESSABLE = 422
      UNKNOWN_FORM_MESSAGE = "no form named %<name>s in %<view>s"

      # Sends the form to its endpoint and answers its return, or nil on a 422 (the errors go to the states).
      def submit(name, **extra)
        form = fetch_form(name)
        clear_errors(form)
        call_endpoint(form.endpoint, body: form_body(form, extra))
      rescue Boto::View::EndpointError => error
        raise unless error.status == UNPROCESSABLE

        distribute_errors(form, error)
        nil
      end

      def reset(name)
        form = fetch_form(name)
        form.fields.each { write_state(_1.name, nil) }
        clear_errors(form)
      end

      private

      def fetch_form(name)
        self.class.definition.forms.fetch(name) do
          raise ArgumentError, format(UNKNOWN_FORM_MESSAGE, name: name.inspect, view: self.class.name)
        end
      end

      def clear_errors(form)
        form.fields.each { write_state(form.field_error_state(_1), nil) }
        write_state(form.errors_state, [])
      end

      def form_body(form, extra)
        body = form.fields.to_h { [_1.key, public_send(_1.name)] }
        body.merge(extra.transform_keys(&:to_s))
      end

      # A param of a field goes to that field; the rest, and the messages with no param, go to the form's errors.
      def distribute_errors(form, error)
        return write_state(form.errors_state, error.messages) if error.errors.empty?

        unplaced = error.errors.filter_map { |param, messages| place_error(form, param, messages.first) }
        write_state(form.errors_state, unplaced + (error.messages - error.errors.values.flatten))
        focus_first_invalid(form, error.errors)
      end

      # Gives the message to the field it names; a param no field takes is returned, prefixed, for the form's errors.
      def place_error(form, param, message)
        field = form.fields.find { _1.key == param }
        return "#{param} #{message}" unless field

        write_state(form.field_error_state(field), message)
        nil
      end

      def focus_first_invalid(form, errors)
        field = form.fields.find { errors.key?(_1.key) }
        browser.focus("##{form.name}_#{field.name}") if field
      end
    end
  end
end
