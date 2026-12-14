# frozen_string_literal: true

require "test_helper"

module AttachmentTestShop
  class Upload < Boto::Model
    timestamps false
    field :image, Boto::Attachment
    field :cover, Boto::Attachment, required: false
  end

  class UploadRepository < Boto::Repository
    entity Upload
    table :uploads
  end
end

AttachmentTestShop::Upload.compile!(ids: :integer)

# A Boto::Attachment is stored as its to_h in a json column: text on SQLite, jsonb on PostgreSQL.
module AttachmentTestHelpers
  PHOTO = Boto::Attachment.new(service: "local", key: "uploads/a1/photo.png", filename: "photo.png",
                               content_type: "image/png", size: 2048, checksum: "9f86d081")
  COVER = Boto::Attachment.new(service: "s3", key: "uploads/b2/cover.jpg", filename: "cover.jpg",
                               content_type: "image/jpeg", size: 0, checksum: "2c26b46b")
end

class AttachmentTest < Minitest::Test
  include AttachmentTestHelpers

  REPO = AttachmentTestShop::UploadRepository
  UPLOAD = AttachmentTestShop::Upload
  TABLES = [
    "CREATE TABLE uploads (id INTEGER PRIMARY KEY, image TEXT NOT NULL, cover TEXT)"
  ].freeze

  def setup
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(AttachmentTestShop, @pool)
    REPO.prepare!(@pool)
  end

  def teardown
    Boto::Database::Connections.unregister(AttachmentTestShop)
    @pool.disconnect
  end

  def test_create_and_find_return_the_same_attachments
    created = REPO.create(image: PHOTO, cover: COVER)

    assert_equal UPLOAD.new(id: 1, image: PHOTO, cover: COVER), created
    assert_equal created, REPO.find(1)
    assert_instance_of Boto::Attachment, REPO.find(1).image
  end

  def test_an_optional_attachment_left_out_is_stored_as_null_and_read_as_nil
    REPO.create(image: PHOTO)

    assert_nil REPO.find(1).cover
    assert_equal PHOTO, REPO.find(1).image
  end

  def test_update_writes_and_reads_the_attachment_back
    REPO.create(image: PHOTO)

    REPO.update(1, image: COVER, cover: PHOTO)

    assert_equal UPLOAD.new(id: 1, image: COVER, cover: PHOTO), REPO.find(1)
  end

  def test_check_accepts_the_json_column_on_sqlite
    assert_nil REPO.check!(@pool)
  end
end

class AttachmentPostgresTest < Minitest::Test
  include AttachmentTestHelpers

  URL = ENV.fetch("BOTO_TEST_POSTGRES_URL", nil)
  REPO = AttachmentTestShop::UploadRepository
  UPLOAD = AttachmentTestShop::Upload

  def setup
    skip "set BOTO_TEST_POSTGRES_URL to run the PostgreSQL attachment test" unless URL

    @pool = Boto::Orm.connect(URL)
    drop_table
    @pool.execute("CREATE TABLE uploads (id SERIAL PRIMARY KEY, image jsonb NOT NULL, cover jsonb)")
    Boto::Database::Connections.register(AttachmentTestShop, @pool)
    REPO.prepare!(@pool)
  end

  def teardown
    return unless @pool

    Boto::Database::Connections.unregister(AttachmentTestShop)
    drop_table
    @pool.disconnect
  end

  def test_create_and_find_round_trip_on_postgres
    REPO.create(image: PHOTO, cover: COVER)

    assert_equal UPLOAD.new(id: 1, image: PHOTO, cover: COVER), REPO.find(1)
  end

  def test_an_optional_attachment_left_out_reads_as_nil_on_postgres
    REPO.create(image: PHOTO)

    assert_nil REPO.find(1).cover
  end

  def test_check_accepts_the_jsonb_column_on_postgres
    assert_nil REPO.check!(@pool)
  end

  private

  def drop_table = @pool.execute("DROP TABLE IF EXISTS uploads")
end
