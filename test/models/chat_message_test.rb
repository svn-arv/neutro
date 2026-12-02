require "test_helper"

class ChatMessageTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @user = User.create!(email: "member@neutro.test", password: "password123")
    @conversation = Conversation.open(account: @account, user: @user, question: "what expires?")
  end

  # Default status follows the role to avoid repetition in every caller.
  def build_message(**overrides)
    attributes = { conversation: @conversation, account: @account, user: @user,
                   role: :question, content: "hi" }.merge(overrides)
    attributes[:status] = :answered if attributes[:role] == :answer && !attributes.key?(:status)
    ChatMessage.new(attributes)
  end

  test "a message needs a role the app knows" do
    assert_not build_message(role: :shout).valid?
    assert build_message(role: :answer).valid?
  end

  test "content cannot be blank" do
    assert_not build_message(content: " ").valid?
  end

  test "the thread scope is one conversation" do
    other = Conversation.open(account: @account, user: @user, question: "and codes?")
    mine = build_message(content: "mine").tap(&:save!)
    build_message(conversation: other, content: "elsewhere").save!

    assert_equal [ mine ], ChatMessage.thread_for(conversation: @conversation).to_a
  end

  test "the thread reads oldest first, so it renders as a conversation" do
    first = build_message(content: "first").tap(&:save!)
    second = build_message(content: "second", role: :answer).tap(&:save!)

    assert_equal [ first, second ], ChatMessage.thread_for(conversation: @conversation).to_a
  end

  test "sources default to none rather than nil, so views never guard" do
    assert_equal [], build_message.tap(&:save!).sources
  end

  test "history is the thread in vendor-neutral turns, oldest first" do
    build_message(content: "what expires?").save!
    build_message(role: :answer, content: "Vouchers expire.").save!

    assert_equal [ { role: :user, content: "what expires?" }, { role: :assistant, content: "Vouchers expire." } ],
                 ChatMessage.history_for(conversation: @conversation)
  end

  # Conversations are semantic boundaries. Without them, old questions from other
  # conversations could provide context for new ones.
  test "history stops at the edge of its own conversation" do
    elsewhere = Conversation.open(account: @account, user: @user, question: "unrelated")
    build_message(conversation: elsewhere, content: "about parking permits").save!
    build_message(conversation: elsewhere, role: :answer, content: "Permits renew yearly.").save!
    build_message(content: "about vouchers").save!

    history = ChatMessage.history_for(conversation: @conversation)

    assert_equal [ "about vouchers" ], history.map { |turn| turn[:content] }
  end

  test "history leaves a question's own brackets alone" do
    build_message(content: "what does the [2] in the invoice mean?").save!

    assert_equal "what does the [2] in the invoice mean?",
                 ChatMessage.history_for(conversation: @conversation).sole[:content]
  end

  test "history keeps the spacing inside an answer untouched" do
    build_message(role: :answer, content: "Run `a  b` [1] then `c   d`.").save!

    assert_equal "Run `a  b` then `c   d`.",
                 ChatMessage.history_for(conversation: @conversation).sole[:content]
  end

  test "a declined exchange is left out of history entirely" do
    build_message(content: "what expires?").save!
    build_message(role: :answer, status: :declined, content: "Not in the knowledge base yet.").save!
    kept = build_message(content: "and codes?").tap(&:save!)
    kept_answer = build_message(role: :answer, status: :answered, content: "Codes are single-use.").tap(&:save!)

    history = ChatMessage.history_for(conversation: @conversation)

    assert_equal [ kept.content, kept_answer.content ], history.map { |turn| turn[:content] }
  end

  test "history drops citation markers from earlier answers" do
    build_message(role: :answer, content: "Vouchers expire [1]. Codes are single-use [2, 3].").save!

    assert_equal "Vouchers expire. Codes are single-use.",
                 ChatMessage.history_for(conversation: @conversation).sole[:content]
  end

  # Full-width citations replay source numbers from other questions. Stripping
  # must remove them and any trailing space.
  test "a full-width bracket citation is dropped from history too" do
    build_message(role: :answer, content: "Vouchers expire 【1】. Codes are single-use 【2, 3】.").save!

    assert_equal "Vouchers expire. Codes are single-use.",
                 ChatMessage.history_for(conversation: @conversation).sole[:content]
  end

  test "history keeps only the most recent turns, so cost per question stays bounded" do
    12.times { |i| build_message(content: "q#{i}").save!(validate: false) }

    history = ChatMessage.history_for(conversation: @conversation)

    assert_equal ChatMessage::HISTORY_LIMIT, history.length
    assert_equal "q11", history.last[:content], "the newest turn must survive the cap"
  end

  test "a conversation with nothing in it yet has no history" do
    assert_empty ChatMessage.history_for(conversation: @conversation)
  end

  # Question is recorded before generation starts, so it sits in its own thread
  # when the job reads history. Otherwise it would reach the model twice.
  test "the question being answered right now is not sent back as its own context" do
    build_message(content: "what expires?").save!
    build_message(role: :answer, status: :pending, content: nil).save!

    assert_empty ChatMessage.history_for(conversation: @conversation)
  end

  # These states have no model output. Allowing blank text avoids inventing reasons
  # and keeps refusals the model wrote distinct from ones it never saw.
  test "a declined answer is allowed to carry no text" do
    build_message(content: "what expires?").save!
    answer = build_message(role: :answer, status: :declined, content: nil)

    assert answer.valid?, answer.errors.full_messages.to_sentence
  end

  test "a capped answer is allowed to carry no text" do
    build_message(content: "what expires?").save!
    answer = build_message(role: :answer, status: :capped, content: nil)

    assert answer.valid?, answer.errors.full_messages.to_sentence
    assert answer.awaiting_content?
  end

  # A cap in the middle removes only its exchange. Dropping what surrounds it
  # would silently shorten every later answer's memory.
  test "a cap in the middle of a thread takes only its own exchange out of history" do
    build_message(content: "what expires?").save!
    build_message(role: :answer, content: "Vouchers expire in 30 days.").save!
    build_message(content: "and the codes?").save!
    build_message(role: :answer, status: :capped, content: nil).save!
    build_message(content: "who approves them?").save!
    build_message(role: :answer, content: "Finance approves them.").save!

    history = ChatMessage.history_for(conversation: @conversation)

    assert_equal [ "what expires?", "Vouchers expire in 30 days.", "who approves them?", "Finance approves them." ],
                 history.map { |turn| turn[:content] }
  end

  test "an exchange that produced no answer stays out of history whatever stopped it" do
    %i[declined stopped failed capped].each do |status|
      conversation = Conversation.open(account: @account, user: @user, question: "q")
      ChatMessage.create!(conversation: conversation, account: @account, user: @user,
                          role: :question, content: "did this land?")
      ChatMessage.create!(conversation: conversation, account: @account, user: @user,
                          role: :answer, status: status, content: "leftover text")

      assert_empty ChatMessage.history_for(conversation: conversation), "#{status} leaked into history"
    end
  end
end
