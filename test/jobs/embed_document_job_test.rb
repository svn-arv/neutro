require "test_helper"

class EmbedDocumentJobTest < ActiveJob::TestCase
  test "performs the embedding action end to end" do
    account = Account.create!(name: "Acme", subdomain: "acme")
    uploader = User.create!(email: "uploader@neutro.test", password: "password123")
    document = Actions::UploadDocument.call(account: account, uploaded_by: uploader,
                                            filename: "a.md", content: "# A\n\nbody")

    EmbedDocumentJob.perform_now(document)

    assert document.reload.processed?
    assert_operator document.chunks.count, :>, 0
  end

  # Document stuck pending shows as processing forever. Failures must settle with a visible status.
  test "an embedding the upstream never accepted is settled, not left pending" do
    account = Account.create!(name: "Globex", subdomain: "globex")
    uploader = User.create!(email: "uploader@neutro.test", password: "password123")
    document = Actions::UploadDocument.call(account: account, uploaded_by: uploader,
                                            filename: "b.md", content: "# B\n\nbody")

    stub_singleton(Actions::EmbedDocument, :call,
                   ->(**) { raise AI::Provider::TransientFailure, "429 from the upstream" }) do
      perform_enqueued_jobs { EmbedDocumentJob.perform_now(document) }
    end

    assert_predicate document.reload, :failed?
  end
end
