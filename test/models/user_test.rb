require "test_helper"

class UserTest < ActiveSupport::TestCase
  # The thread is personal, and chat_messages carries a foreign key to users, so
  # without this the row blocks the delete and a person cannot be removed at all.
  test "removing a person takes their chat messages with them" do
    account = Account.create!(name: "Acme", subdomain: "acme")
    user = User.create!(email: "asker@neutro.test", password: "password123")
    Membership.create!(account: account, user: user, role: :owner)
    conversation = Conversation.open(account: account, user: user, question: "what expires?")
    ChatMessage.create!(conversation: conversation, account: account, user: user,
                        role: :question, content: "what expires?")

    assert_difference -> { ChatMessage.count }, -1 do
      user.destroy!
    end
  end
end
