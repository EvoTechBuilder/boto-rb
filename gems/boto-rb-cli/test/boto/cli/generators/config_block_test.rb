# frozen_string_literal: true

require "test_helper"

class Boto::CLI::Generators::ConfigBlockTest < Minitest::Test
  ConfigBlock = Boto::CLI::Generators::ConfigBlock
  PATH = "config/app.rb"

  def test_a_missing_file_is_created_with_the_block_and_the_line
    assert_equal <<~RUBY, ConfigBlock.add(nil, "app.storage :test", PATH)
      # frozen_string_literal: true

      Boto.configure do |app|
        app.storage :test
      end
    RUBY
  end

  def test_the_line_goes_before_the_last_end_of_the_block
    content = "Boto.configure do |app|\n  # app.api_version :v1\nend\n"

    assert_equal "Boto.configure do |app|\n  # app.api_version :v1\n  app.storage :local\nend\n",
                 ConfigBlock.add(content, "app.storage :local", PATH)
  end

  def test_a_line_already_there_leaves_the_content_as_it_is
    content = "Boto.configure do |app|\n  app.storage :local\nend\n"

    assert_same content, ConfigBlock.add(content, "app.storage :local", PATH)
  end

  def test_another_storage_line_is_refused
    content = "Boto.configure do |app|\n  app.storage :other\nend\n"

    error = assert_raises(Boto::CLI::Error) { ConfigBlock.add(content, "app.storage :local", PATH) }

    assert_equal "config/app.rb already sets app.storage (change that line by hand)", error.message
  end

  def test_a_file_without_the_block_is_refused
    error = assert_raises(Boto::CLI::Error) { ConfigBlock.add("puts 1\n", "app.storage :local", PATH) }

    assert_equal "config/app.rb has no Boto.configure block to add the line to", error.message
  end

  def test_a_last_line_without_newline_is_still_the_end
    content = "Boto.configure do |app|\nend"

    assert_equal "Boto.configure do |app|\n  app.storage :test\nend",
                 ConfigBlock.add(content, "app.storage :test", PATH)
  end
end
