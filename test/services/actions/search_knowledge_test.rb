require "test_helper"

module Actions
  class SearchKnowledgeTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
      @document = Actions::UploadDocument.call(
        account: @account, uploaded_by: @uploader, filename: "vouchers.md",
        content: "# Vouchers\n\nVoucher expiry is 30 days."
      )
      Actions::EmbedDocument.call(document: @document)
    end

    test "returns this account's nearest chunks with their documents" do
      results = Actions::SearchKnowledge.call(account: @account, query: "voucher expiry")

      assert_operator results.size, :>, 0
      assert_equal @document, results.first.document
      assert results.first.neighbor_distance.present?
    end

    test "never returns another tenant's chunks, even with identical content" do
      other_account = Account.create!(name: "Beta", subdomain: "beta")
      other_doc = Actions::UploadDocument.call(
        account: other_account, uploaded_by: @uploader, filename: "vouchers.md",
        content: "# Vouchers\n\nVoucher expiry is 30 days."
      )
      Actions::EmbedDocument.call(document: other_doc)

      results = Actions::SearchKnowledge.call(account: @account, query: "voucher expiry")

      assert results.any?
      assert(results.all? { |chunk| chunk.account_id == @account.id }, "cross-tenant chunk leaked into search")
    end

    # Rebuild sets account model; question placed in new space while chunks in old.
    # Cosine across models returns meaningless number, so filter old chunks.
    # The driving example is marketing getting an answer out of engineering's
    # documents. A team names who owns a document, it never gates who retrieves it.
    test "documents owned by two teams both reach a reader in neither" do
      @document.update!(team: Team.create!(account: @account, name: "Engineering"))
      second = Actions::UploadDocument.call(account: @account, uploaded_by: @uploader,
                                            filename: "refunds.md", content: "# Refunds\n\nVoucher refunds take 30 days.")
      Actions::EmbedDocument.call(document: second)
      second.update!(team: Team.create!(account: @account, name: "Support"))

      found = Actions::SearchKnowledge.call(account: @account, query: "voucher expiry").map(&:document).uniq

      assert_includes found, @document
      assert_includes found, second, "a team the reader is not in must not narrow retrieval"
    end

    test "chunks the current model did not build are not searched" do
      @account.update!(embedding_model: AI::EmbeddingModels.ids.first)

      results = Actions::SearchKnowledge.call(account: @account, query: "voucher expiry")

      assert_empty results, "these chunks were built by another model"
    end

    test "a document already rebuilt is searchable while the rest still are not" do
      @account.update!(embedding_model: AI::EmbeddingModels.ids.first)
      @document.chunks.update_all(embedding_model: AI::EmbeddingModels.ids.first)

      results = Actions::SearchKnowledge.call(account: @account, query: "voucher expiry")

      assert_equal @document, results.first.document
    end

    # No choice means no second model. Filtering on pin would empty old accounts' search.
    test "an account that never picked a model searches everything it has" do
      results = Actions::SearchKnowledge.call(account: @account, query: "voucher expiry")

      assert results.any?
    end

    test "meters the query embedding tokens" do
      before = @account.metered("embedding_tokens")

      Actions::SearchKnowledge.call(account: @account, query: "voucher expiry")

      assert_operator @account.metered("embedding_tokens"), :>, before
    end
  end
end
