# frozen_string_literal: true

class Scheduling::SpecialtyRepository < Boto::Repository
  entity Scheduling::Specialty
  table :specialties
end
