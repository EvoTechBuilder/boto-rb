# frozen_string_literal: true

class Scheduling::AdministratorRepository < Boto::Repository
  entity Scheduling::Administrator
  table :administrators
end
