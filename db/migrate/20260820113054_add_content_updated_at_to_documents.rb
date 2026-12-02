class AddContentUpdatedAtToDocuments < ActiveRecord::Migration[8.1]
  # Staleness on a citation needs "when the text last changed", which updated_at
  # is not: every re-embed writes the row to mark it processed, and a model
  # rebuild re-embeds the whole corpus.
  def up
    add_column :documents, :content_updated_at, :datetime, null: false, default: -> { "CURRENT_TIMESTAMP" }
    # Exact for any document nobody has re-embedded, and the closest guess for
    # the rest.
    execute "UPDATE documents SET content_updated_at = updated_at"
  end

  def down
    remove_column :documents, :content_updated_at
  end
end
