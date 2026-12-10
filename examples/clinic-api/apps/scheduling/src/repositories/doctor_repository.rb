# frozen_string_literal: true

class Scheduling::DoctorRepository < Boto::Repository
  entity Scheduling::Doctor
  table :doctors
end
