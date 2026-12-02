module Actions
  # Tenant-scoped dense-only search. Text index was removed after hybrid search was slower; GIN remains for future reconsideration.
  class SearchKnowledge
    def self.call(account:, query:, limit: 8)
      provider = AI::Provider.for(account)
      # Mismatch here returns confident nonsense; the question must be in the same space as its documents.
      embedding = provider.embed([ query ], input_type: "query", model: account.embedding_model)
      Actions::RecordUsage.call(account: account, embedding_tokens: embedding.total_tokens)

      searchable(account).nearest_neighbors(:embedding, embedding.vectors.first, distance: "cosine")
                         .includes(:document).limit(limit)
    end

    # During rebuilds, chunks are in two model spaces; cosine across them is meaningless. Don't filter accounts that never chose.
    def self.searchable(account)
      chunks = DocumentChunk.where(account: account)
      return chunks unless account.embedding_model?

      chunks.where(embedding_model: account.embedding_model)
    end
    private_class_method :searchable
  end
end
