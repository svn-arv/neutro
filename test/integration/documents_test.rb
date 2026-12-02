require "test_helper"

class DocumentsTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)

    other_account = Account.create!(name: "Beta", subdomain: "beta")
    other_user = User.create!(email: "beta@neutro.test", password: "password123")
    Document.create!(account: other_account, uploaded_by: other_user, title: "Beta Secret Playbook",
                     body: "classified", source_filename: "secret.md", checksum: "b1")

    sign_in @member
    host! "acme.example.com"
  end

  test "index lists only this account's documents" do
    Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                     body: "hello", source_filename: "handbook.md", checksum: "a1")

    get documents_path

    assert_response :success
    assert_match "Acme Handbook", @response.body
    assert_no_match "Beta Secret Playbook", @response.body
  end

  test "uploads a single markdown file" do
    file = Rack::Test::UploadedFile.new(StringIO.new("# Voucher Logic\n\nExpiry is 30 days."), "text/markdown", original_filename: "vouchers.md")

    assert_difference -> { @account.documents.count } => 1 do
      post documents_path, params: { document: { file: file } }
    end

    follow_redirect!
    assert_match "Voucher Logic", @response.body
    assert_equal @member, @account.documents.sole.uploaded_by
  end

  test "uploads a zip archive of markdown files" do
    buffer = Zip::OutputStream.write_buffer do |zos|
      zos.put_next_entry("one.md")
      zos.write("# One")
      zos.put_next_entry("two.md")
      zos.write("# Two")
    end
    buffer.rewind
    file = Rack::Test::UploadedFile.new(buffer, "application/zip", original_filename: "docs.zip")

    assert_difference -> { @account.documents.count } => 2 do
      post documents_path, params: { document: { file: file } }
    end

    assert_redirected_to documents_path
  end

  test "uploads a PDF and cites it by page" do
    file = Rack::Test::UploadedFile.new(file_fixture("billing-handbook.pdf"), "application/pdf")

    assert_difference -> { @account.documents.count } => 1 do
      post documents_path, params: { document: { file: file } }
    end

    document = @account.documents.sole
    Actions::EmbedDocument.call(document: document)

    assert_match "Refunds take 5 working days", document.body
    assert_includes document.chunks.map(&:heading_path), "Billing handbook › Page 1"
  end

  test "a zip carrying PDFs imports them alongside the markdown" do
    buffer = Zip::OutputStream.write_buffer do |zos|
      zos.put_next_entry("notes.md")
      zos.write("# Notes")
      zos.put_next_entry("handbook.pdf")
      zos.write(file_fixture("billing-handbook.pdf").binread)
    end
    buffer.rewind
    file = Rack::Test::UploadedFile.new(buffer, "application/zip", original_filename: "docs.zip")

    assert_difference -> { @account.documents.count } => 2 do
      post documents_path, params: { document: { file: file } }
    end
  end

  # Arbitrary bytes raise deep in upload path; handle it as a 422, not 500.
  test "an unsupported file type is refused with a message, not an error page" do
    file = Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1a\n\x00\x01binary"), "image/png", original_filename: "diagram.png")

    assert_no_difference -> { @account.documents.count } do
      post documents_path, params: { document: { file: file } }
    end

    assert_redirected_to new_document_path
    follow_redirect!
    assert_match(/\.md|markdown|PDF/i, @response.body)
  end

  test "index and show subscribe to the account's live document stream" do
    doc = Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                           body: "hello", source_filename: "handbook.md", checksum: "a1")

    get documents_path
    assert_select "turbo-cable-stream-source"
    assert_select "li#document_#{doc.id}"

    get document_path(doc)
    assert_select "turbo-cable-stream-source"
    assert_select "[id=?]", "status_document_#{doc.id}"
  end

  test "show renders the document body" do
    doc = Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                           body: "The voucher expires in 30 days.", source_filename: "handbook.md", checksum: "a1")

    get document_path(doc)

    assert_response :success
    assert_match "voucher expires", @response.body
  end

  test "a member deletes their own document" do
    doc = Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                           body: "hello", source_filename: "handbook.md", checksum: "a1")

    assert_difference -> { @account.documents.count } => -1 do
      delete document_path(doc)
    end

    assert_redirected_to documents_path
  end

  # Ownership is the permission; teammate access denied as surely as another account's.
  test "a member cannot delete a teammate's document" do
    teammate = User.create!(email: "teammate@neutro.test", password: "password123")
    Membership.create!(user: teammate, account: @account, role: :member)
    doc = Document.create!(account: @account, uploaded_by: teammate, title: "Their Handbook",
                           body: "hello", source_filename: "theirs.md", checksum: "a2")

    assert_no_difference -> { @account.documents.count } do
      delete document_path(doc)
    end

    assert_redirected_to documents_path
  end

  test "an admin deletes a teammate's document" do
    admin = User.create!(email: "admin@neutro.test", password: "password123")
    Membership.create!(user: admin, account: @account, role: :admin)
    doc = Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                           body: "hello", source_filename: "handbook.md", checksum: "a1")

    sign_in admin

    assert_difference -> { @account.documents.count } => -1 do
      delete document_path(doc)
    end

    assert_redirected_to documents_path
  end

  # No button that bounces; the same rule as the nav link, applied per document.
  test "the delete button shows only on a document you may delete" do
    teammate = User.create!(email: "teammate@neutro.test", password: "password123")
    Membership.create!(user: teammate, account: @account, role: :member)
    mine = Document.create!(account: @account, uploaded_by: @member, title: "Mine",
                            body: "hello", source_filename: "mine.md", checksum: "a1")
    theirs = Document.create!(account: @account, uploaded_by: teammate, title: "Theirs",
                              body: "hello", source_filename: "theirs.md", checksum: "a2")

    get document_path(mine)
    assert_select "form[action=?]", document_path(mine)

    get document_path(theirs)
    assert_select "form[action=?]", document_path(theirs), count: 0
  end

  # Chunks power search; delete them so removed docs stop answering questions.
  test "deleting a document takes its chunks with it" do
    doc = Actions::UploadDocument.call(account: @account, uploaded_by: @member,
                                       filename: "vouchers.md",
                                       content: "# Vouchers\n\nVoucher expiry is 30 days.")
    Actions::EmbedDocument.call(document: doc)
    assert doc.chunks.any?

    assert_difference -> { DocumentChunk.count } => -doc.chunks.count do
      delete document_path(doc)
    end
  end

  # Upload key is (account, filename), no ownership; re-upload is how members replace docs.
  test "a teammate re-uploading the same filename overwrites the document" do
    Actions::UploadDocument.call(account: @account, uploaded_by: @member,
                                 filename: "handbook.md", content: "# Handbook\n\nExpiry is 30 days.")
    teammate = User.create!(email: "teammate@neutro.test", password: "password123")
    Membership.create!(user: teammate, account: @account, role: :member)
    sign_in teammate
    file = Rack::Test::UploadedFile.new(StringIO.new("# Handbook\n\nExpiry is 60 days."), "text/markdown", original_filename: "handbook.md")

    assert_no_difference -> { @account.documents.count } do
      post documents_path, params: { document: { file: file } }
    end

    assert_match "60 days", @account.documents.sole.body
  end

  test "the edit form is reachable from the document and prefilled with its body" do
    doc = Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                           body: "The voucher expires in 30 days.", source_filename: "handbook.md", checksum: "a1")

    get document_path(doc)
    assert_select "a[href=?]", edit_document_path(doc)

    get edit_document_path(doc)
    assert_response :success
    assert_select "textarea", text: /voucher expires in 30 days/
  end

  # Edit must re-embed or search keeps answering from old text.
  test "editing a document replaces the text search reads" do
    doc = Actions::UploadDocument.call(account: @account, uploaded_by: @member, filename: "vouchers.md",
                                       content: "# Vouchers\n\nVoucher expiry is 30 days.")
    Actions::EmbedDocument.call(document: doc)

    patch document_path(doc), params: { document: { body: "# Vouchers\n\nVoucher expiry is 60 days." } }

    assert_redirected_to document_path(doc)
    doc.reload
    assert_equal 2, doc.version
    assert doc.pending?
    Actions::EmbedDocument.call(document: doc)
    chunk_text = doc.chunks.map(&:content).join(" ")
    assert_match "60 days", chunk_text
    assert_no_match(/30 days/, chunk_text)
  end

  test "editing the first heading renames the document" do
    doc = Actions::UploadDocument.call(account: @account, uploaded_by: @member, filename: "vouchers.md",
                                       content: "# Vouchers\n\nExpiry is 30 days.")

    patch document_path(doc), params: { document: { body: "# Voucher Rules\n\nExpiry is 30 days." } }

    assert_equal "Voucher Rules", doc.reload.title
  end

  # Form permission must match upload permission (both allow edit).
  test "a member edits a teammate's document" do
    teammate = User.create!(email: "teammate@neutro.test", password: "password123")
    Membership.create!(user: teammate, account: @account, role: :member)
    doc = Document.create!(account: @account, uploaded_by: teammate, title: "Theirs",
                           body: "hello", source_filename: "theirs.md", checksum: "a2")

    patch document_path(doc), params: { document: { body: "corrected" } }

    assert_equal "corrected", doc.reload.body
  end

  test "a blank body is refused and leaves the document as it was" do
    doc = Document.create!(account: @account, uploaded_by: @member, title: "Acme Handbook",
                           body: "The voucher expires in 30 days.", source_filename: "handbook.md", checksum: "a1")

    patch document_path(doc), params: { document: { body: "" } }

    assert_response :unprocessable_entity
    assert_equal "The voucher expires in 30 days.", doc.reload.body
    assert_equal 1, doc.version
  end

  # Textarea posts CRLF; normalize to detect no-op saves and skip re-embedding.
  test "saving an unchanged body does not re-embed" do
    doc = Actions::UploadDocument.call(account: @account, uploaded_by: @member, filename: "vouchers.md",
                                       content: "# Vouchers\n\nExpiry is 30 days.")
    doc.update!(status: :processed)

    assert_no_enqueued_jobs only: EmbedDocumentJob do
      patch document_path(doc), params: { document: { body: "# Vouchers\r\n\r\nExpiry is 30 days." } }
    end

    doc.reload
    assert doc.processed?
    assert_equal 1, doc.version
  end
end
