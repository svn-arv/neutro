require "test_helper"

module Actions
  class EmbedDocumentTest < ActiveSupport::TestCase
    class FailingProvider < AI::Provider
      def embed(_texts, input_type: "document", model: nil)
        raise AI::Provider::RequestFailed, "boom"
      end
    end

    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
      @document = Actions::UploadDocument.call(
        account: @account, uploaded_by: @uploader, filename: "vouchers.md",
        content: "# Vouchers\n\nExpiry is 30 days.\n\n## Codes\n\nCodes are single-use."
      )
    end

    test "chunks, embeds, and marks the document processed" do
      Actions::EmbedDocument.call(document: @document)

      chunks = @document.chunks.order(:position)
      assert_equal 2, chunks.size
      assert_equal [ "Vouchers", "Vouchers › Codes" ], chunks.map(&:heading_path)
      assert_equal [ 0, 1 ], chunks.map(&:position)
      assert(chunks.all? { |c| c.account_id == @account.id })
      assert(chunks.all? { |c| c.embedding.size == 1024 })
      assert @document.reload.processed?
    end

    # Re-embed writes mark processed. Reading staleness off `updated_at` would false-date everything on model change.
    test "embedding does not make a document look freshly written" do
      @document.update!(content_updated_at: 1.year.ago)
      written = @document.content_updated_at

      Actions::EmbedDocument.call(document: @document)

      assert_equal written, @document.reload.content_updated_at
      assert_operator @document.updated_at, :>, written
    end

    test "re-embedding swaps chunks without duplicates" do
      Actions::EmbedDocument.call(document: @document)

      updated = Actions::UploadDocument.call(
        account: @account, uploaded_by: @uploader, filename: "vouchers.md",
        content: "# Vouchers\n\nExpiry is now 60 days."
      )
      Actions::EmbedDocument.call(document: updated)

      chunks = updated.chunks.reload
      assert_equal 1, chunks.size
      assert_match "60 days", chunks.sole.content
      assert_equal updated.version, chunks.sole.document_version
    end

    test "a provider failure marks the document failed and keeps the old chunks" do
      Actions::EmbedDocument.call(document: @document)
      old_chunk_ids = @document.chunks.pluck(:id).sort

      result = Actions::EmbedDocument.call(document: @document, provider: FailingProvider.new)

      assert result.failed?
      assert_equal old_chunk_ids, @document.chunks.pluck(:id).sort, "old chunks must survive a failed re-embed"
    end

    class RateLimitedProvider < AI::Provider
      def embed(_texts, input_type: "document", model: nil)
        raise AI::Provider::TransientFailure, "429 from the upstream"
      end
    end

    # Rate limit may clear. Marking failed would blame the document, not the upstream rate limit.
    test "a rate limit leaves the document alone for another attempt" do
      assert_raises(AI::Provider::TransientFailure) do
        Actions::EmbedDocument.call(document: @document, provider: RateLimitedProvider.new)
      end

      assert_predicate @document.reload, :pending?
    end

    class OutOfAllowanceProvider < AI::Provider
      def embed(_texts, input_type: "document", model: nil)
        raise AI::Provider::AllowanceExceeded, "the day's free quota"
      end
    end

    # Allowance doesn't clear without topup or day change, unlike a rate limit. Retries would be wasted.
    test "an exhausted allowance settles the document instead of waiting for a retry" do
      result = Actions::EmbedDocument.call(document: @document, provider: OutOfAllowanceProvider.new)

      assert_predicate result, :failed?
    end

    test "the account's chosen model is what its documents are embedded with" do
      @account.update!(embedding_model: AI::EmbeddingModels.ids.first)
      provider = AI::FakeProvider.new

      Actions::EmbedDocument.call(document: @document, provider: provider)

      assert_equal AI::EmbeddingModels.ids.first, provider.requested_embedding_model
    end

    test "an account that never picked one asks for none, rather than a blank" do
      provider = AI::FakeProvider.new

      Actions::EmbedDocument.call(document: @document, provider: provider)

      assert_nil provider.requested_embedding_model
    end

    # Partial rebuild leaves vectors from two models in one table. The stamp is what makes the split visible.
    test "each chunk records the model that actually produced it" do
      Actions::EmbedDocument.call(document: @document)

      assert_equal [ AI::FakeProvider::EMBED_MODEL ], @document.chunks.reload.pluck(:embedding_model).uniq
    end

    test "records embedding token usage for the account" do
      Actions::EmbedDocument.call(document: @document)

      meter = @account.meters.sole
      assert_equal [ "embedding_tokens", "month", Date.current.beginning_of_month ],
                   [ meter.metric, meter.period, meter.period_start ]
      assert_operator meter.value, :>, 0
    end
  end
end
