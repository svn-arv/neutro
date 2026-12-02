module Actions
  # Chunks and embeds atomically (new and delete in one transaction) so search
  # never sees half-updated documents.
  class EmbedDocument
    def self.call(document:, provider: nil)
      account = document.account
      Current.account = account
      provider ||= AI::Provider.for(account)

      chunks = Chunker.chunk(document.body)
      embedding = provider.embed(chunks.map(&:content), model: account.embedding_model)

      ActiveRecord::Base.transaction do
        new_ids = chunks.zip(embedding.vectors).map do |chunk, vector|
          document.chunks.create!(
            account: account,
            position: chunk.position,
            content: chunk.content,
            heading_path: chunk.heading_path,
            token_count: chunk.token_count,
            document_version: document.version,
            embedding: vector,
            embedding_model: embedding.model
          ).id
        end
        document.chunks.where.not(id: new_ids).delete_all
        document.update!(status: :processed)
      end

      Actions::RecordUsage.call(account: account, embedding_tokens: embedding.total_tokens)
      document
    rescue AI::Provider::TransientFailure
      # Stays pending for retry; marking it failed wrongly asks the user to
      # re-upload.
      raise
    rescue StandardError => e
      Rails.logger.error("EmbedDocument failed for document ##{document.id}: #{e.class}: #{e.message}")
      document.update!(status: :failed)
      document
    end
  end
end
