require "test_helper"

module Actions
  class UploadDocumentTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
    end

    def upload(filename: "vouchers.md", content: "# Voucher Logic\n\nExpiry is 30 days.")
      Actions::UploadDocument.call(account: @account, uploaded_by: @uploader, filename: filename, content: content)
    end

    test "creates a pending document titled from the first heading" do
      doc = upload

      assert doc.persisted?
      assert_equal "Voucher Logic", doc.title
      assert_equal "vouchers.md", doc.source_filename
      assert_equal Digest::SHA256.hexdigest("# Voucher Logic\n\nExpiry is 30 days."), doc.checksum
      assert_equal 1, doc.version
      assert doc.pending?
    end

    test "falls back to the filename when content has no heading" do
      doc = upload(filename: "docs/misc-notes.md", content: "plain text")
      assert_equal "misc-notes", doc.title
    end

    test "re-uploading identical content is a no-op" do
      doc = upload
      doc.update!(status: :processed)

      again = upload

      assert_equal doc.id, again.id
      assert_equal 1, Document.count
      assert_equal 1, again.version
      assert again.reload.processed?, "unchanged content must not reset processing"
    end

    test "changed content bumps the version and resets status" do
      doc = upload
      doc.update!(status: :processed)

      updated = upload(content: "# Voucher Logic\n\nExpiry is now 60 days.")

      assert_equal doc.id, updated.id
      assert_equal 2, updated.version
      assert updated.pending?
      assert_match "60 days", updated.body
    end

    test "new and changed content enqueue embedding; a no-op does not" do
      assert_enqueued_with(job: EmbedDocumentJob) { upload }
      assert_no_enqueued_jobs { upload }
      assert_enqueued_with(job: EmbedDocumentJob) { upload(content: "# Voucher Logic\n\nChanged.") }
    end

    # Staleness on a citation is read off this, so it has to mean "when the text
    # last changed" and nothing else.
    test "content_updated_at moves only when the content does" do
      doc = travel_to(1.year.ago) { upload }
      first = doc.content_updated_at
      assert_in_delta 1.year.ago, first, 5.seconds

      assert_equal first, upload.content_updated_at, "a no-op must not make a document look current"

      updated = upload(content: "# Voucher Logic\n\nExpiry is now 60 days.")
      assert_operator updated.content_updated_at, :>, first
    end

    test "the same filename in another account is an independent document" do
      upload
      other = Account.create!(name: "Beta", subdomain: "beta")
      doc = Actions::UploadDocument.call(account: other, uploaded_by: @uploader, filename: "vouchers.md", content: "different")

      assert doc.persisted?
      assert_equal 2, Document.count
    end
  end
end
