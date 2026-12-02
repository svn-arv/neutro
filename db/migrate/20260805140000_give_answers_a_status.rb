class GiveAnswersAStatus < ActiveRecord::Migration[8.1]
  def up
    # Only answer rows carry one. A question's own state is entirely described by
    # the answer sitting under it, and giving question rows a second, always-null
    # column would invite code to read the wrong one.
    add_column :chat_messages, :status, :string

    # answered/declined were a boolean; the new states are the ones a boolean
    # could not hold: still running, abandoned, and blew up.
    execute <<~SQL
      UPDATE chat_messages
      SET status = CASE WHEN answered THEN 'answered' ELSE 'declined' END
      WHERE role = 'answer'
    SQL

    remove_column :chat_messages, :answered

    # A pending answer has no text yet, and a stopped or failed one never will.
    # The model still requires it for every state that does.
    change_column_null :chat_messages, :content, true

    # An exchange is answered by one job. Two pending answers in one conversation
    # means a double submit got through, and the second would strand the first.
    add_index :chat_messages, :conversation_id, unique: true,
              where: "status = 'pending'", name: "index_one_pending_answer_per_conversation"
  end

  def down
    remove_index :chat_messages, name: "index_one_pending_answer_per_conversation"
    execute "DELETE FROM chat_messages WHERE content IS NULL"
    change_column_null :chat_messages, :content, false
    add_column :chat_messages, :answered, :boolean, null: false, default: true

    execute <<~SQL
      UPDATE chat_messages SET answered = (status = 'answered') WHERE role = 'answer'
    SQL

    remove_column :chat_messages, :status
  end
end
