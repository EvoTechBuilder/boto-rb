# frozen_string_literal: true

Boto::Template.define :spa do |t|
  t.folder "apps"
  t.frontend true
  t.summary "React frontend with Vite and a typed client for its APIs"
end
