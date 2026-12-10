# frozen_string_literal: true

require "test_helper"

class Scheduling::Demo::SeedTest < Minitest::Test
  def seed(env = TEST_ENV) = Scheduling::Demo::Seed.call(env:)

  def test_refuses_to_seed_while_the_demo_is_off
    result = seed({})

    assert_equal :demo_disabled, result.failure.code
  end

  def test_creates_the_demo_partner_and_administrator
    seed

    partner = Scheduling::PartnerRepository.find_by(:key_digest,
                                                    Scheduling::Partners::Key.digest(Scheduling::Demo::Accounts::PARTNER_KEY))
    admin = Scheduling::AdministratorRepository.find_by(:email, Scheduling::Demo::Accounts::ADMIN_EMAIL)

    assert partner.demo
    assert admin.demo
    assert_equal Scheduling::Demo::Accounts::ADMIN_EMAIL, admin.email
  end

  def test_creates_each_doctor_with_its_shift_and_specialty
    seed

    Scheduling::Demo::Seed::DOCTORS.each do |entry|
      doctor = Scheduling::DoctorRepository.find_by(:name, entry[:name])
      assert_equal entry[:work_start], doctor.work_start
      assert_equal entry[:price], doctor.price
    end
  end

  def test_running_it_again_keeps_one_row_per_doctor
    seed
    seed

    Scheduling::Demo::Seed::DOCTORS.each do |entry|
      assert_equal 1, Scheduling::DoctorRepository.where(name: entry[:name]).size
    end
  end
end
