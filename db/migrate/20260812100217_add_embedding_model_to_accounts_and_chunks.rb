class AddEmbeddingModelToAccountsAndChunks < ActiveRecord::Migration[8.0]
  def change
    # Nil on both means the adapter's pin, which is what every existing row was
    # built with. Backfilling a name would claim a measurement nobody took.
    add_column :accounts, :embedding_model, :string
    add_column :document_chunks, :embedding_model, :string

    # A rebuild is one job per document, so a failure partway leaves two models'
    # vectors in one table. Without this column they are indistinguishable and
    # search silently compares across them; with it the account can be told.
    add_index :document_chunks, [ :account_id, :embedding_model ]
  end
end
