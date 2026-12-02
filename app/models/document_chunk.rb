class DocumentChunk < ApplicationRecord
  belongs_to :document
  belongs_to :account

  has_neighbors :embedding, dimensions: AI::Provider::EMBEDDING_DIMENSIONS

  validates :content, presence: true
  validates :position, :token_count, :document_version, presence: true
end
