require "test_helper"

module Actions
  class AnswerQuestionTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @user = User.create!(email: "asker@neutro.test", password: "password123")
      @document = Actions::UploadDocument.call(
        account: @account, uploaded_by: @user, filename: "vouchers.md",
        content: "# Vouchers\n\nVoucher expiry is 30 days."
      )
      Actions::EmbedDocument.call(document: @document)
      @conversation = Conversation.open(account: @account, user: @user, question: "opening question")
    end

    def confident_question
      @document.chunks.sole.content
    end

    def pending_answer(question = confident_question)
      Actions::RecordQuestion.call(conversation: @conversation, question: question)
    end

    class FailingProvider < AI::FakeProvider
      def generate(*, **) = raise("the vendor is down")
    end

    # Long enough to cross the flush threshold more than once, so there is
    # something to throttle and something to observe before the answer settles.
    STREAMED = ("Vouchers expire 30 days after issue and no extension is granted [1]. " * 6).strip

    class StreamingProvider < AI::FakeProvider
      attr_reader :rows_while_writing

      def initialize(answer, **options)
        super(**options)
        @answer = answer
      end

      def generate(_question, _chunks, history: [], model: nil)
        @rows_while_writing = []
        (1..4).each do |quarter|
          yield STREAMED[0, STREAMED.length * quarter / 4]
          @rows_while_writing << ChatMessage.where(id: @answer.id).pick(:status, :content)
        end
        Generation.new(text: STREAMED, total_tokens: 10, model: model.presence)
      end
    end

    # Distinct from StoppingProvider below, which stops before writing anything.
    # This one stops after the reader has already watched text arrive.
    class StopWhileWritingProvider < AI::FakeProvider
      def initialize(answer, **options)
        super(**options)
        @answer = answer
      end

      def generate(_question, _chunks, history: [], model: nil)
        yield STREAMED[0, 200]
        @answer.update!(status: :stopped)
        yield STREAMED
        Generation.new(text: STREAMED, total_tokens: 10, model: nil)
      end
    end

    # The thread is server-rendered, so partial text must reach the row mid-stream,
    # not just when the answer settles.
    test "a long answer reaches the row as it is written, not only at the end" do
      answer = pending_answer
      provider = StreamingProvider.new(answer)

      Actions::AnswerQuestion.call(answer: answer, provider: provider)

      written = provider.rows_while_writing.select { |_status, content| content.present? }
      assert written.any?, "the reader should see text before the answer settles"
      assert(written.all? { |status, _content| status == "pending" })
      assert(written.any? { |_status, content| content.length < STREAMED.length })
      assert_equal STREAMED, answer.reload.content
      assert_predicate answer, :answered?
    end

    # An unfinished answer is untrustworthy: it stops mid-sentence, before citations,
    # so stopping must discard the partial text.
    test "stopping mid-stream discards the text the reader watched arrive" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: StopWhileWritingProvider.new(answer))

      answer.reload
      assert_predicate answer, :stopped?
      assert_nil answer.content
    end

    class CappedProvider < AI::FakeProvider
      def generate(*, **) = raise(AI::Provider::AllowanceExceeded, "402 from the upstream")
    end

    class RateLimitedProvider < AI::FakeProvider
      def generate(*, **) = raise(AI::Provider::TransientFailure, "429 from the upstream")
    end

    # The model marks its own refusal, which the gate cannot detect from distance alone.
    class DecliningProvider < AI::FakeProvider
      def generate(question, chunks, history: [], model: nil)
        AI::Provider::Generation.new(text: "The sources do not mention that. Vouchers expire in 30 days [1].",
                                     total_tokens: super.total_tokens, covered: false)
      end
    end

    # The only stub that reads the marker like production does; others build verdicts by hand.
    # Without this path, unit tests stay green while production reverts to distance scoring.
    class MarkingProvider < AI::FakeProvider
      def generate(*, **)
        generation_for(text: "#{AI::Provider::COVERAGE_MARKER}\nNo source covers that.", total_tokens: 5)
      end
    end

    # Stops mid-generation to exercise the mid-flight check.
    class StoppingProvider < AI::FakeProvider
      def initialize(answer, **options)
        super(**options)
        @answer = answer
      end

      def generate(*, **)
        @answer.update!(status: :stopped)
        super
      end
    end

    test "a confident question fills the answer it was waiting on" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer)

      assert_predicate answer.reload, :answered?
      assert answer.content.present?
      assert_equal "Vouchers", answer.sources.first["title"]
    end

    test "a question nothing covers is declined rather than answered" do
      answer = pending_answer("entirely unrelated gibberish query")

      Actions::AnswerQuestion.call(answer: answer)

      assert_predicate answer.reload, :declined?
      assert answer.sources.any?, "nearest documents still surface on a no-answer"
    end

    # A vendor fault must not erase the reader's question.
    test "a vendor failure marks the answer failed and keeps the question" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: FailingProvider.new)

      assert_predicate answer.reload, :failed?
      assert_nil answer.content
      assert_equal confident_question,
                   ChatMessage.thread_for(conversation: @conversation).find_by(role: :question).content
    end

    # Generation is the slow part; the mid-flight check honours stops before writing.
    test "an answer stopped while it was generating is never written" do
      answer = pending_answer
      answer.update!(status: :stopped)

      Actions::AnswerQuestion.call(answer: answer)

      assert_predicate answer.reload, :stopped?
      assert_nil answer.content
    end

    test "an answer already settled is not answered a second time" do
      answer = pending_answer
      Actions::AnswerQuestion.call(answer: answer)
      first = answer.reload.content

      Actions::AnswerQuestion.call(answer: answer)

      assert_equal first, answer.reload.content
    end

    # Recording the retrieval score allows later analysis against real traffic, not just fixtures.
    test "answering logs what retrieval scored, apart from the transcript" do
      answer = pending_answer

      assert_difference -> { Query.count }, 1 do
        Actions::AnswerQuestion.call(answer: answer)
      end

      query = Query.last
      assert_equal confident_question, query.question
      assert_in_delta 0.0, query.retrieval_confidence, 0.01
      assert query.answered
      assert_equal @user, query.user
    end

    # The gap log records coverage regardless of stopping, which must happen mid-generation
    # to reach the check.
    test "a question the asker gave up on is still logged as asked" do
      answer = pending_answer

      assert_difference -> { Query.count }, 1 do
        Actions::AnswerQuestion.call(answer: answer, provider: StoppingProvider.new(answer))
      end

      assert_predicate answer.reload, :stopped?
      assert_nil answer.content, "stopping still wins on the answer itself"
    end

    # A gap log fault must not discard text the vendor was already billed for.
    test "a broken gap log does not cost the answer it was logging" do
      answer = pending_answer

      stub_singleton(Actions::RecordQuery, :call, ->(**) { raise "the log is down" }) do
        Actions::AnswerQuestion.call(answer: answer)
      end

      assert_predicate answer.reload, :answered?
      assert answer.content.present?
    end

    # A vendor failure loses the retrieval score before the gap log can record it.
    test "a vendor failure logs nothing, because the score is lost with it" do
      answer = pending_answer

      assert_no_difference -> { Query.count } do
        Actions::AnswerQuestion.call(answer: answer, provider: FailingProvider.new)
      end
    end

    # The sidebar orders by last use, and the answer landing is the last thing
    # that happens in an exchange.
    test "answering brings its conversation back to the top" do
      answer = pending_answer
      @conversation.update!(last_message_at: 1.hour.ago)

      Actions::AnswerQuestion.call(answer: answer)

      assert_operator @conversation.reload.last_message_at, :>, 1.minute.ago
    end

    def broadcast_targets(&block)
      capture_turbo_stream_broadcasts([ @conversation, :thread ], &block).map { |s| s["target"] }
    end

    def broadcast_for(target, &block)
      capture_turbo_stream_broadcasts([ @conversation, :thread ], &block)
        .find { |stream| stream["target"] == target }
    end

    # Broadcasts render with no request, so this is the one place helpers fail;
    # targets are named to catch missing ones.
    test "settling an answer updates the thread, the evidence and the composer" do
      answer = pending_answer

      targets = broadcast_targets { Actions::AnswerQuestion.call(answer: answer) }

      assert_equal [ ActionView::RecordIdentifier.dom_id(answer), "ask-evidence", "ask-composer" ].sort,
                   targets.sort
    end

    # Without the composer in that set the input stays disabled and Stop stays on
    # screen after the answer has arrived, until something navigates.
    test "the composer stops waiting the moment the answer lands" do
      answer = pending_answer

      composer = broadcast_for("ask-composer") { Actions::AnswerQuestion.call(answer: answer) }

      assert_nil composer.at("input[name=q]")["disabled"], "the input is usable again"
      assert composer.at("input[type=submit]"), "Ask is back"
      assert_nil composer.at("form[action$='/stop']"), "Stop is gone"
    end

    # The pane keeps the newest answer with sources; an empty answer must not clear it.
    test "an exchange that produced no answer leaves the earlier evidence alone" do
      Actions::AnswerQuestion.call(answer: pending_answer)
      answered = @conversation.latest_sources
      assert answered.any?, "the first exchange put something in the pane"

      second = pending_answer("entirely unrelated gibberish query")
      evidence = broadcast_for("ask-evidence") { second.update!(status: :stopped) }

      assert_match answered.first["title"], evidence.to_html
      assert_equal answered, @conversation.reload.latest_sources
    end

    # Failed and stopped states must render correctly, since that's when templates are most fragile.
    test "a failed answer renders and broadcasts rather than blanking the thread" do
      answer = pending_answer

      assert_turbo_stream_broadcasts [ @conversation, :thread ], count: 3 do
        Actions::AnswerQuestion.call(answer: answer, provider: FailingProvider.new)
      end
      assert_predicate answer.reload, :failed?
    end

    test "a stopped answer renders and broadcasts, so open pages stop waiting too" do
      answer = pending_answer

      assert_turbo_stream_broadcasts [ @conversation, :thread ], count: 3 do
        answer.update!(status: :stopped)
      end
    end

    test "a declined answer broadcasts too, links to nearest documents and all" do
      answer = pending_answer("entirely unrelated gibberish query")

      assert_turbo_stream_broadcasts [ @conversation, :thread ], count: 3 do
        Actions::AnswerQuestion.call(answer: answer)
      end
    end

    # Broadcasts are user-scoped, not account-scoped, to avoid delivering to teammates.
    test "nothing is broadcast to the account at large" do
      answer = pending_answer

      assert_no_turbo_stream_broadcasts [ @account, :thread ] do
        Actions::AnswerQuestion.call(answer: answer)
      end
    end

    # Capped and failed need different messages, so they need different states.
    test "an exhausted allowance is its own state, not a failure" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: CappedProvider.new)

      assert answer.reload.capped?
      assert_nil answer.content
    end

    # Restricted accounts need their own state and message; they will never reach reset dates.
    test "a restricted account is its own state, not a cap" do
      @account.update!(status: :restricted)
      answer = pending_answer

      # Raises if it is ever reached, which is how this also asserts that a
      # restricted question is refused before anything is sent.
      Actions::AnswerQuestion.call(answer: answer, provider: FailingProvider.new)

      assert answer.reload.restricted?
      assert_nil answer.content
      assert answer.sources.any?, "what it would have read is kept"
    end

    # A restricted ask that retrieval answered must not be filed as a gap.
    test "a restricted ask is logged as the covered question it was, not as a gap" do
      @account.update!(status: :restricted)
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: FailingProvider.new)

      query = Query.order(:created_at).last
      assert query.answered
      assert_empty Query.gaps.to_a
    end

    # On the page, restriction outranks the coverage verdict; the gap log still
    # records the coverage verdict.
    test "a restricted account asking something uncovered still files the gap" do
      @account.update!(status: :restricted)
      answer = pending_answer("entirely unrelated gibberish query")

      Actions::AnswerQuestion.call(answer: answer, provider: FailingProvider.new)

      assert answer.reload.restricted?, "not declined: the reader cannot act on a coverage message"
      assert_not Query.order(:created_at).last.answered
      assert_equal 1, Query.gaps.to_a.size
    end

    # Rate limits must reach the job layer so retry_on can retry; faults are settled here.
    test "a rate limit is left for the job to retry, not settled as a failure" do
      answer = pending_answer

      assert_raises(AI::Provider::TransientFailure) do
        Actions::AnswerQuestion.call(answer: answer, provider: RateLimitedProvider.new)
      end

      assert_predicate answer.reload, :pending?
    end

    # A cap hit is a question the corpus could answer; filing it as a gap sends someone to write what exists.
    test "a cap is logged as the covered question it was, not as a gap" do
      answer = pending_answer

      assert_difference -> { Query.count }, 1 do
        Actions::AnswerQuestion.call(answer: answer, provider: CappedProvider.new)
      end

      query = Query.order(:created_at).last
      assert query.answered, "the corpus covered this; only the payment for it failed"
      assert_not_nil query.retrieval_confidence
    end

    # Status follows the answer, not the distance, so refusals are declined not answered.
    test "a refusal the model wrote itself is declined, not answered" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: DecliningProvider.new)

      assert_predicate answer.reload, :declined?
    end

    # The gap log records refusals as gaps (unanswered), not as covered questions.
    test "a refusal reaches the gap log as a gap, not as a covered question" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: DecliningProvider.new)

      assert_not Query.last.answered, "the model said the sources did not cover this"
      assert_not_nil Query.last.retrieval_confidence, "what retrieval scored is still worth keeping"
    end

    # A refusal may cite an adjacent fact; the model's words must be kept to show all covered facts.
    test "a refusal keeps the model's words, including anything the sources did cover" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: DecliningProvider.new)

      assert_equal "The sources do not mention that. Vouchers expire in 30 days [1].", answer.reload.content
      assert answer.sources.any?, "nearest documents still surface on a no-answer"
    end

    test "a refusal in the model's own words reaches the open page" do
      answer = pending_answer

      message = broadcast_for(ActionView::RecordIdentifier.dom_id(answer)) do
        Actions::AnswerQuestion.call(answer: answer, provider: DecliningProvider.new)
      end

      assert_match "The sources do not mention that.", message.to_html
    end

    # The marker path: model writes it, provider reads it, row settles on it,
    # reader never sees the token.
    test "a marked refusal is read off the answer, all the way to the row" do
      answer = pending_answer

      Actions::AnswerQuestion.call(answer: answer, provider: MarkingProvider.new)

      assert_predicate answer.reload, :declined?
      assert_equal "No source covers that.", answer.content
      assert_not Query.last.answered
    end

    # Gate-made declines have no model words; content empty distinguishes them from model refusals.
    test "a decline the gate made has no model words to keep" do
      answer = pending_answer("entirely unrelated gibberish query")

      Actions::AnswerQuestion.call(answer: answer)

      assert_predicate answer.reload, :declined?
      assert_nil answer.content
    end
  end
end
