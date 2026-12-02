class AddHelpfulToQueries < ActiveRecord::Migration[8.1]
  # The rating lives on the query rather than on the message, because a query
  # outlives the conversation and the author it came from, and a rated answer is
  # exactly the kind whose thread gets tidied away.
  def change
    add_column :queries, :helpful, :boolean
    add_reference :chat_messages, :query, null: true, foreign_key: { on_delete: :nullify }
  end
end
