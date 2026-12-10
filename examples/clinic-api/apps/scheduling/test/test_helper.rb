# frozen_string_literal: true

require "minitest/autorun"
require "rack/mock"
require "boto"

SOLUTION_ROOT = File.expand_path("../../..", __dir__)
BOOT = Boto::Boot.new(Boto::Botofile.load(File.join(SOLUTION_ROOT, "Botofile")), root: SOLUTION_ROOT)
APP = BOOT.app("scheduling", env_name: "test")

# Fixtures built with the app's own repositories, and requests with the token of the test plugins.
module SchedulingSupport
  AUTHORIZATION = "Bearer test-token"

  def new_specialty(name: "Cardiologia") = Scheduling::SpecialtyRepository.create(name:)

  def new_doctor(specialty: new_specialty, price: BigDecimal("150.00"), slot_minutes: 60, work_start: 9, work_end: 12)
    Scheduling::DoctorRepository.create(name: "Dra. Lima", specialty_id: specialty.id, price:, slot_minutes:,
                                        work_start:, work_end:)
  end

  def new_appointment(doctor, starts_at:)
    Scheduling::AppointmentRepository.create(doctor_id: doctor.id, patient_name: "Ana", starts_at:,
                                             ends_at: starts_at + 3600, price: doctor.price)
  end

  def http(method, path, body: nil)
    env = { "CONTENT_TYPE" => "application/json", "HTTP_AUTHORIZATION" => AUTHORIZATION }
    env[:input] = JSON.generate(body) if body
    Rack::MockRequest.new(APP).request(method.to_s.upcase, path, env)
  end

  def json(response) = JSON.parse(response.body)
end

# Every test runs in a transaction that is rolled back, so the rows of one test never reach the next.
module RollbackEachTest
  def run(...) = Scheduling::DoctorRepository.test_transaction { super }
end

Minitest::Test.include(SchedulingSupport)
Minitest::Test.prepend(RollbackEachTest)
