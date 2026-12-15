# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class Boto::CLI::Warnings::LocalTimeWithoutZoneTest < Minitest::Test
  PROJECT = "agenda"
  APPOINTMENT = "src/models/appointment.rb"
  APPOINTMENT_SOURCE = "class Appointment\n  # Boto::LocalTime is named here only\n  field :starts_at, Boto::LocalTime\nend\n"
  MESSAGE = "apps/agenda/src/models/appointment.rb:3: Boto::LocalTime without time_zone in the Botofile " \
            'works in UTC; declare time_zone "<zone>" in the Botofile'

  def test_local_time_without_time_zone_warns_with_file_and_line
    assert_equal [MESSAGE], warnings_for({ APPOINTMENT => APPOINTMENT_SOURCE })
  end

  def test_local_time_with_time_zone_does_not_warn
    assert_empty warnings_for({ APPOINTMENT => APPOINTMENT_SOURCE }, time_zone: "America/Sao_Paulo")
  end

  def test_project_without_local_time_does_not_warn
    assert_empty warnings_for({ APPOINTMENT => "class Appointment\n  field :starts_at, Time\nend\n" })
  end

  def test_local_time_in_tests_does_not_warn
    assert_empty warnings_for({ "test/models/appointment_test.rb" => APPOINTMENT_SOURCE })
  end

  private

  def warnings_for(files, time_zone: nil)
    Dir.mktmpdir do |dir|
      files.each { |path, content| write(dir, path, content) }
      Boto::CLI::Warnings::LocalTimeWithoutZone.new(project: project, dir: dir, time_zone: time_zone).warnings
    end
  end

  def write(dir, relative_path, content)
    path = File.join(dir, relative_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def project
    Boto::Project.new(name: PROJECT, template: :webapi, refs: [], line: 1)
  end
end
