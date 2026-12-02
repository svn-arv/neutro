class CreateConversations < ActiveRecord::Migration[8.1]
  def up
    create_table :conversations do |t|
      t.references :account, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      # Nullable because the rows that predate this migration have no honest
      # title: each one merges every topic that person ever asked about.
      t.string :title
      # Denormalized so the sidebar can order without joining every thread.
      t.datetime :last_message_at, null: false

      t.timestamps
    end

    add_index :conversations, [ :account_id, :user_id, :last_message_at ]

    # index: false because the [conversation_id, created_at] index below already
    # leads with this column, and the thread is never read without an ordering.
    add_reference :chat_messages, :conversation, foreign_key: true, index: false

    # One conversation per person per organization, holding everything they had
    # already asked. There is no split point in the existing data: the thread was
    # continuous by construction, and any boundary invented here would be a guess.
    execute <<~SQL
      INSERT INTO conversations (account_id, user_id, title, last_message_at, created_at, updated_at)
      SELECT account_id, user_id, NULL, MAX(created_at), MIN(created_at), MAX(created_at)
      FROM chat_messages
      GROUP BY account_id, user_id
    SQL

    execute <<~SQL
      UPDATE chat_messages
      SET conversation_id = conversations.id
      FROM conversations
      WHERE conversations.account_id = chat_messages.account_id
        AND conversations.user_id = chat_messages.user_id
    SQL

    change_column_null :chat_messages, :conversation_id, false

    add_index :chat_messages, [ :conversation_id, :created_at ]
    # Superseded: the thread is read by conversation now, never by person.
    remove_index :chat_messages, [ :account_id, :user_id, :created_at ]
  end

  def down
    add_index :chat_messages, [ :account_id, :user_id, :created_at ]
    remove_index :chat_messages, [ :conversation_id, :created_at ]
    remove_reference :chat_messages, :conversation, foreign_key: true
    drop_table :conversations
  end
end
