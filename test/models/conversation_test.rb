require "test_helper"

class ConversationTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @user = User.create!(email: "member@neutro.test", password: "password123")
  end

  def open_conversation(account: @account, user: @user, question: "what expires?")
    Conversation.open(account: account, user: user, question: question)
  end

  # This scope is the only way to look up a conversation by id; /ask/:id is a new surface.
  test "a conversation is owned by one person inside one organization" do
    other_user = User.create!(email: "other@neutro.test", password: "password123")
    other_account = Account.create!(name: "Globex", subdomain: "globex")
    mine = open_conversation
    open_conversation(user: other_user)
    open_conversation(account: other_account)

    assert_equal [ mine ], Conversation.owned_by(account: @account, user: @user).to_a
  end

  test "another member of the same organization cannot reach mine by id" do
    teammate = User.create!(email: "teammate@neutro.test", password: "password123")
    mine = open_conversation

    assert_raises(ActiveRecord::RecordNotFound) do
      Conversation.owned_by(account: @account, user: teammate).find(mine.id)
    end
  end

  # Ordered by last use, not by creation: returning to an old conversation to ask
  # a follow-up should bring it back to the top of the sidebar.
  test "conversations list by most recently used" do
    older = open_conversation(question: "older")
    newer = open_conversation(question: "newer")
    older.update!(last_message_at: 1.minute.from_now)

    assert_equal [ older, newer ], Conversation.owned_by(account: @account, user: @user).to_a
  end

  # The title is the asker's own first question rather than a generated summary,
  # so opening a conversation costs no extra vendor call.
  test "a conversation is titled by the question that opened it" do
    assert_equal "what expires?", open_conversation.title
  end

  test "a long opening question is cut to a label rather than filling the sidebar" do
    conversation = open_conversation(question: "what happens to a voucher " * 12)

    assert_operator conversation.title.length, :<=, Conversation::TITLE_LENGTH
    assert conversation.title.end_with?("…"), "the cut should be visible"
  end

  # Rows that predate conversations were merged into one per person, and there is
  # no honest title for a blob spanning every topic they ever asked about.
  test "the conversation carrying pre-existing messages says what it is" do
    untitled = Conversation.create!(account: @account, user: @user, last_message_at: Time.current)

    assert_equal "Earlier questions", untitled.display_title
  end

  test "a titled conversation displays its own title" do
    assert_equal "what expires?", open_conversation.display_title
  end

  # The association is required; without it deletion raises InvalidForeignKey.
  test "deleting a conversation takes its messages with it" do
    conversation = open_conversation
    ChatMessage.create!(conversation: conversation, account: @account, user: @user,
                        role: :question, content: "what expires?")

    assert_difference -> { ChatMessage.count }, -1 do
      conversation.destroy!
    end
  end

  test "deleting an organization takes its conversations with it" do
    open_conversation

    assert_difference -> { Conversation.count }, -1 do
      @account.destroy!
    end
  end

  test "deleting a person takes their conversations with them" do
    open_conversation

    assert_difference -> { Conversation.count }, -1 do
      @user.destroy!
    end
  end

  test "a conversation can be answered by any model on the list" do
    conversation = open_conversation

    conversation.generation_model = AI::GenerationModels.ids.first

    assert_predicate conversation, :valid?
  end

  # Conversations without a model answer on the adapter's pin, which is valid.
  test "no model is a valid state, not a missing one" do
    conversation = open_conversation

    conversation.generation_model = nil

    assert_predicate conversation, :valid?
  end

  test "a model nobody measured cannot be set from a tampered form" do
    conversation = open_conversation

    conversation.generation_model = "openai/gpt-oss-20b:free"

    assert_not conversation.valid?
    assert_includes conversation.errors[:generation_model], "is not a model this app offers"
  end

  # A valid model choice must stay valid; the composer touches it on every question.
  test "a conversation whose model later left the list can still be written to" do
    conversation = open_conversation
    conversation.update_column(:generation_model, "delisted/model")

    conversation.last_message_at = Time.current

    assert_predicate conversation, :valid?
  end

  test "a conversation can be answered by a model its own organization named" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture",
                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })

    conversation = open_conversation
    conversation.generation_model = "anthropic/claude-sonnet-4"

    assert_predicate conversation, :valid?
  end

  test "a model another organization named is not offered here" do
    Account.create!(name: "Globex", subdomain: "globex", ai_api_key: "account-provisioned-key-fixture",
                    ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })

    conversation = open_conversation
    conversation.generation_model = "anthropic/claude-sonnet-4"

    assert_not conversation.valid?
  end
end
