require "test_helper"
require "turbo/broadcastable/test_helper"

class DocumentBroadcastsTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper
  include ActiveJob::TestHelper

  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
    @document = Document.create!(account: @account, uploaded_by: @uploader, title: "T",
                                 body: "b", source_filename: "t.md", checksum: "c")
    clear_enqueued_jobs
  end

  test "a status change broadcasts row and chip replaces on the account stream" do
    streams = capture_turbo_stream_broadcasts([ @account, :documents ]) do
      perform_enqueued_jobs { @document.update!(status: :processed) }
    end

    assert_equal 2, streams.size
    assert_equal %w[replace replace], streams.map { |s| s["action"] }
    targets = streams.map { |s| s["target"] }
    assert_includes targets, "document_#{@document.id}"
    assert_includes targets, "status_document_#{@document.id}"
  end

  test "a change that does not touch status broadcasts nothing" do
    streams = capture_turbo_stream_broadcasts([ @account, :documents ]) do
      perform_enqueued_jobs { @document.update!(title: "Renamed") }
    end

    assert_empty streams
  end
end
