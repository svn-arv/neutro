require "test_helper"

module Actions
  class ReembedKnowledgeTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
      @documents = [ "vouchers.md", "payroll.md" ].map do |filename|
        Actions::UploadDocument.call(account: @account, uploaded_by: @uploader, filename: filename,
                                     content: "# #{filename}\n\nSomething worth retrieving.")
      end
      @documents.each { |document| Actions::EmbedDocument.call(document: document) }
      @model = AI::EmbeddingModels.ids.first
    end

    test "the chosen model is what the account keeps" do
      Actions::ReembedKnowledge.call(account: @account, model: @model)

      assert_equal @model, @account.reload.embedding_model
    end

    # Every document, not just failed ones. Old and new vectors must be in one space for search.
    test "every document is queued, and reads as pending until its turn comes" do
      assert_enqueued_jobs @documents.size, only: EmbedDocumentJob do
        Actions::ReembedKnowledge.call(account: @account, model: @model)
      end

      assert(@documents.all? { |document| document.reload.pending? })
    end

    # Validating early prevents queueing every document to hit 400 errors, emptying the corpus.
    test "an unlisted model is refused before anything is queued" do
      assert_no_enqueued_jobs only: EmbedDocumentJob do
        assert_raises(AI::EmbeddingModels::NotOffered) do
          Actions::ReembedKnowledge.call(account: @account, model: "nobody/nothing")
        end
      end

      assert_nil @account.reload.embedding_model
      assert(@documents.all? { |document| document.reload.processed? })
    end

    # Rebuild is the most expensive operation. Scoped to prevent cross-account accidents.
    test "only this account's documents are queued" do
      elsewhere = Account.create!(name: "Globex", subdomain: "globex")
      theirs = Actions::UploadDocument.call(account: elsewhere, uploaded_by: @uploader,
                                            filename: "theirs.md", content: "# Theirs\n\nNot ours.")
      Actions::EmbedDocument.call(document: theirs)

      assert_enqueued_jobs @documents.size, only: EmbedDocumentJob do
        Actions::ReembedKnowledge.call(account: @account, model: @model)
      end

      assert_predicate theirs.reload, :processed?
    end

    # Old vectors stay until each job replaces them atomically. Upfront deletion would empty search.
    test "the old vectors are left in place for their own job to swap" do
      Actions::ReembedKnowledge.call(account: @account, model: @model)

      assert_operator @account.document_chunks.count, :>, 0
    end

    test "reports how many documents the rebuild covers" do
      assert_equal @documents.size, Actions::ReembedKnowledge.call(account: @account, model: @model)
    end
  end
end
