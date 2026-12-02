module Actions
  # Vectors from two models don't compare, so this is a full rebuild, not an on-upload setting.
  class ReembedKnowledge
    def self.call(account:, model:)
      raise AI::EmbeddingModels::NotOffered, "#{model.inspect} is not a model this app offers" unless AI::EmbeddingModels.listed?(model)

      documents = account.documents
      # Keep old chunks until jobs swap them; clearing now would empty search and lose the corpus if upstream fails.
      ActiveRecord::Base.transaction do
        account.update!(embedding_model: model)
        documents.update_all(status: :pending, updated_at: Time.current)
      end

      documents.each { |document| EmbedDocumentJob.perform_later(document) }
      documents.size
    end
  end
end
