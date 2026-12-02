require "test_helper"

module Actions
  # Retrieval and confidence gate; what becomes of the result is in AnswerQuestion.
  class AskKnowledgeTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
      @document = Actions::UploadDocument.call(
        account: @account, uploaded_by: @uploader, filename: "vouchers.md",
        content: "# Vouchers\n\nVoucher expiry is 30 days."
      )
      Actions::EmbedDocument.call(document: @document)
    end

    # FakeProvider embeds identical text identically, so asking with the exact
    # chunk text lands at distance ~0 — the confident branch, deterministically.
    def confident_question
      chunk = @document.chunks.sole
      chunk.content
    end

    def conversation_for(email)
      user = User.create!(email: email, password: "password123")
      Conversation.open(account: @account, user: user, question: "opening question")
    end

    # An exchange as the thread holds it, rather than by running the whole path.
    def record(conversation, question:, answer:, status: :answered)
      owner = { conversation: conversation, account: conversation.account, user: conversation.user }
      ChatMessage.create!(**owner, role: :question, content: question)
      ChatMessage.create!(**owner, role: :answer, status: status, content: answer)
    end

    test "answers with citations when retrieval is confident" do
      result = Actions::AskKnowledge.call(account: @account, question: confident_question)

      assert result.answered
      assert result.answer.present?
      assert_equal @document, result.chunks.first.document
    end

    test "declines honestly below the confidence floor" do
      result = Actions::AskKnowledge.call(account: @account, question: "entirely unrelated gibberish query")

      assert_not result.answered
      assert_nil result.answer
      assert result.chunks.any?, "nearest documents still surface on a no-answer"
    end

    test "declines when the account has no chunks at all" do
      empty = Account.create!(name: "Empty", subdomain: "empty")

      result = Actions::AskKnowledge.call(account: empty, question: "anything")

      assert_not result.answered
      assert_empty result.chunks
    end

    # Records what reached the vendor. Subclassing FakeProvider keeps the
    # deterministic embeddings the confident branch depends on.
    class RecordingProvider < AI::FakeProvider
      attr_reader :history

      def generate(question, chunks, history: [], model: nil)
        @history = history
        super
      end
    end

    test "the thread so far reaches the vendor as context" do
      conversation = conversation_for("asker@neutro.test")
      record(conversation, question: "what expires?", answer: "Vouchers expire.")
      provider = RecordingProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: conversation, provider: provider)

      assert_equal [ :user, :assistant ], provider.history.map { |turn| turn[:role] },
                   "the second question should see the first exchange"
    end

    # The question was already recorded, so it's in history unless a pending answer is under it.
    test "the question being asked is not also sent as history" do
      conversation = conversation_for("asker@neutro.test")
      record(conversation, question: confident_question, answer: nil, status: :pending)
      provider = RecordingProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: conversation, provider: provider)

      assert_empty provider.history
    end

    test "an anonymous ask sends no history, since it belongs to no thread" do
      provider = RecordingProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question, provider: provider)

      assert_empty provider.history
    end

    test "another conversation never becomes context" do
      # Two conversations with the same person are as separate as two people's conversations.
      asker = conversation_for("asker@neutro.test")
      elsewhere = Conversation.open(account: @account, user: asker.user, question: "somewhere else")
      record(elsewhere, question: "about parking", answer: "Permits renew yearly.")
      provider = RecordingProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: asker, provider: provider)

      assert_empty provider.history
    end

    # The conversation's account is searched, not the argument; a mismatch crosses organizations.
    test "the conversation decides which account is searched, not the argument beside it" do
      conversation = conversation_for("asker@neutro.test")
      elsewhere = Account.create!(name: "Globex", subdomain: "globex")

      result = Actions::AskKnowledge.call(account: elsewhere, question: confident_question,
                                          conversation: conversation)

      assert result.answered, "retrieval ran against the conversation's own account, which has the document"
      assert_equal @document, result.chunks.first.document
    end

    class CappedProvider < AI::FakeProvider
      def generate(*, **) = raise(AI::Provider::AllowanceExceeded, "402 from the upstream")
    end

    class UnreachableProvider < AI::FakeProvider
      def generate(*, **) = raise("a question that was refused before sending still reached the model")
    end

    # A restriction is permanent; retrieval still runs but nothing is sent.
    test "a restricted account is refused before the question is sent" do
      @account.update!(status: :restricted)

      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          provider: UnreachableProvider.new)

      assert result.restricted
      assert_not result.capped, "restriction is not an allowance that resets tomorrow"
      assert_nil result.answer
      assert result.chunks.any?, "the documents it would have read are still returned"
    end

    test "a restriction does not rewrite what retrieval scored" do
      @account.update!(status: :restricted)

      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          provider: UnreachableProvider.new)

      assert result.answered, "the corpus covered this, and restricting the account does not un-cover it"
    end

    # Nothing was generated, so there is nothing to count.
    test "a restricted question is not metered" do
      @account.update!(status: :restricted)

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 provider: UnreachableProvider.new)

      assert_equal 0, @account.metered("questions")
    end

    # An exhausted allowance returns a result, not an exception, for the gap log.
    test "an exhausted allowance comes back as a capped result, not a raise" do
      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          provider: CappedProvider.new)

      assert result.capped
      assert_nil result.answer
    end

    # The gate ran and the corpus did cover this. What failed afterwards was
    # paying for the sentence, which says nothing about the knowledge base.
    test "a cap does not rewrite what retrieval scored" do
      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          provider: CappedProvider.new)

      assert result.answered, "the confidence gate passed, and a billing ceiling does not un-pass it"
      assert_operator result.chunks.first.neighbor_distance, :<=, Actions::AskKnowledge::CONFIDENCE_DISTANCE_CEILING
    end

    test "a cap is not metered as generation the account never received" do
      Actions::AskKnowledge.call(account: @account, question: confident_question, provider: CappedProvider.new)

      assert_equal 0, @account.metered("generation_tokens")
    end

    # The model marking its own refusal, which is the thing the gate cannot do.
    class DecliningProvider < AI::FakeProvider
      def generate(question, chunks, history: [], model: nil)
        AI::Provider::Generation.new(text: "The sources do not cover that.",
                                     total_tokens: super.total_tokens, covered: false)
      end
    end

    # The gate decides whether to pay; coverage is the model's to say.
    test "the model's own refusal decides coverage, not the distance that let it through" do
      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          provider: DecliningProvider.new)

      assert_not result.answered, "retrieval was confident and the sources still did not cover it"
      assert_equal "The sources do not cover that.", result.answer
      assert result.chunks.any?, "nearest documents still surface on a no-answer"
    end

    # The refusal was generated and billed like any other answer. Metering it as
    # nothing would undercount what the account actually spent.
    test "a refusal is metered, because it was generated and paid for" do
      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 provider: DecliningProvider.new)

      assert_operator @account.metered("generation_tokens"), :>, 0
    end

    test "an answer is counted, whatever model produced it" do
      conversation = conversation_for("asker@neutro.test")
      conversation.update!(generation_model: AI::GenerationModels.all.reject(&:free).first.id)

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: conversation, provider: AI::FakeProvider.new)

      assert_equal 1, @account.metered("questions")
    end

    # Implements the interface rather than subclassing an adapter.
    class PinnedFreeProvider < AI::Provider
      def generate(question, chunks, history: [], model: nil)
        AI::Provider::Generation.new(text: "answer [1].", total_tokens: 5,
                                     model: model.presence || AI::GenerationModels.all.find(&:free).id)
      end
    end

    # A question that chose nothing answers on the adapter's pin, and is still an answer.
    test "a question that chose no model is counted too" do
      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 provider: PinnedFreeProvider.new)

      assert_equal 1, @account.metered("questions")
    end

    # The upstream key ran out, so no answer arrived. Counting it would report
    # consumption the account never received.
    test "a question the upstream refused is not counted" do
      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          provider: CappedProvider.new)

      assert result.capped
      assert_equal 0, @account.metered("questions")
    end

    test "the conversation's chosen model is what the question is asked of" do
      chosen = AI::GenerationModels.ids.first
      conversation = conversation_for("asker@neutro.test")
      conversation.update!(generation_model: chosen)
      provider = AI::FakeProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: conversation, provider: provider)

      assert_equal chosen, provider.requested_model
    end

    # Every conversation opened before the picker existed has no model, and the
    # adapter's own pin is what those keep answering on.
    test "a conversation with no model asks for none, rather than a blank one" do
      provider = AI::FakeProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: conversation_for("asker@neutro.test"), provider: provider)

      assert_nil provider.requested_model
    end

    # The golden-set harness scores a candidate model against the committed corpus,
    # and it has no conversation to hang that choice on.
    test "a model can be named directly, for a caller that has no conversation" do
      provider = AI::FakeProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 model: "openai/gpt-5", provider: provider)

      assert_equal "openai/gpt-5", provider.requested_model
    end

    ACCOUNT_KEY_FIXTURE = "account-provisioned-key-fixture".freeze

    def conversation_on_named_model(email: "asker@neutro.test", model: "anthropic/claude-sonnet-4")
      @account.update!(ai_api_key: ACCOUNT_KEY_FIXTURE, ai_config: { "generation_models" => [ model ] })
      conversation = conversation_for(email)
      conversation.update!(generation_model: model)
      conversation
    end

    test "a model the organization named answers its conversations" do
      conversation = conversation_on_named_model
      provider = AI::FakeProvider.new

      Actions::AskKnowledge.call(account: @account, question: confident_question,
                                 conversation: conversation, provider: provider)

      assert_equal "anthropic/claude-sonnet-4", provider.requested_model
    end

    # The conversation keeps its model choice after the key is cleared; honouring it would run a paid model on the deployment's key uncounted.
    test "a named model does not outlive the key that allowed it" do
      conversation = conversation_on_named_model
      @account.update!(ai_api_key: nil)
      provider = AI::FakeProvider.new

      result = Actions::AskKnowledge.call(account: @account, question: confident_question,
                                          conversation: conversation.reload, provider: provider)

      assert_nil provider.requested_model
      assert result.answered, "the question is still answerable on the pin"
    end

    test "meters generation tokens only when an answer is generated" do
      Actions::AskKnowledge.call(account: @account, question: "entirely unrelated gibberish query")
      assert_equal 0, @account.metered("generation_tokens")

      Actions::AskKnowledge.call(account: @account, question: confident_question)
      assert_operator @account.metered("generation_tokens"), :>, 0
    end
  end
end
