# frozen_string_literal: true

# Builds S3 clients that answer from a Hash of key => body, so no test reaches the network.
module StubS3
  ACCESS_KEY = "AKIATESTTESTTESTTEST"
  SECRET_KEY = "secret-for-tests"
  REGION = "us-east-1"

  def stub_client(files = {})
    client = Aws::S3::Client.new(stub_responses: true, region: REGION,
                                 access_key_id: ACCESS_KEY, secret_access_key: SECRET_KEY)
    client.stub_responses(:put_object, ->(context) { store(files, context) })
    client.stub_responses(:get_object, ->(context) { fetch(files, context) })
    client.stub_responses(:head_object, ->(context) { head(files, context) })
    client.stub_responses(:delete_object, ->(context) { remove(files, context) })
    client
  end

  private

  def store(files, context)
    files[context.params[:key]] = context.params[:body].read
    {}
  end

  def remove(files, context)
    files.delete(context.params[:key])
    {}
  end

  def fetch(files, context)
    body = files[context.params[:key]]
    body ? { body: } : "NoSuchKey"
  end

  def head(files, context)
    files.key?(context.params[:key]) ? { content_length: files[context.params[:key]].bytesize } : "NotFound"
  end
end
