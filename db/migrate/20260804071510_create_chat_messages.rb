class CreateChatMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :chat_messages do |t|
      t.references :account, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :role, null: false
      t.text :content, null: false
      t.boolean :answered, null: false, default: true
      # What was cited at the time. Chunk rows are replaced on every re-embed,
      # so a transcript that pointed at them would rot; this records what the
      # reader actually saw.
      t.jsonb :sources, null: false, default: []

      t.timestamps
    end

    add_index :chat_messages, [ :account_id, :user_id, :created_at ]
  end
end
