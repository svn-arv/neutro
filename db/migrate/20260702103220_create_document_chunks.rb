class CreateDocumentChunks < ActiveRecord::Migration[8.1]
  def change
    enable_extension "vector"

    create_table :document_chunks do |t|
      t.references :document, null: false, foreign_key: true
      # Denormalized so vector search filters by tenant without a join.
      t.references :account, null: false, foreign_key: true
      t.integer :position, null: false
      t.text :content, null: false
      t.string :heading_path, null: false, default: ""
      t.integer :token_count, null: false
      t.integer :document_version, null: false
      t.vector :embedding, limit: 1024, null: false

      t.timestamps
    end
    add_index :document_chunks, %i[document_id position]
    add_index :document_chunks, :embedding, using: :hnsw, opclass: :vector_cosine_ops
  end
end
