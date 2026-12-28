# frozen_string_literal: true

# A template with accented text inside its Ruby code, not only in its HTML.
class RendererAccents < Boto::Component
  selector "renderer-accents"
  state :name, String, default: "João"
end
