require "test_helper"

module Actions
  class EvaluateGoldenSetTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
      doc = Actions::UploadDocument.call(account: @account, uploaded_by: @uploader,
                                         filename: "vouchers.md",
                                         content: "# Vouchers\n\nVoucher expiry is 30 days.")
      Actions::EmbedDocument.call(document: doc)
    end

    test "scores hit rate against expected source files" do
      entries = [
        { "question" => "voucher expiry", "expected" => [ "vouchers.md" ] },
        { "question" => "payroll rules", "expected" => [ "payroll.md" ] }
      ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 2, report.total
      assert_equal 1, report.hits
      assert_in_delta 0.5, report.hit_rate, 0.001
      assert_equal [ false ], report.misses.map { |m| m["expected"].include?("vouchers.md") }
    end

    # Negatives are scored on coverage, not on hit rate; they stay out of retrieval numbers.
    test "a negative is counted apart from the retrieval score" do
      entries = [ { "question" => "how much annual leave do we get", "answerable" => false } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 1, report.negatives
      assert_empty report.false_answers
      assert_equal 0, report.total, "a negative is not scored as a retrieval question"
    end

    # FakeProvider answers whatever passes the gate; this stubs a model that forgot to refuse.
    test "a negative the model answered anyway is reported as a false answer" do
      inside_gate = DocumentChunk.where(account: @account).first.content
      entries = [ { "question" => inside_gate, "answerable" => false } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 1, report.false_answers.size
      assert_in_delta 0.0, report.false_answers.first["distance"], 0.01
      assert_in_delta 0.0, report.nearest_negative, 0.01
    end

    # The model marks its own refusal, which the score must read correctly.
    class DecliningProvider < AI::FakeProvider
      def generate(question, chunks, history: [], model: nil)
        AI::Provider::Generation.new(text: "The sources do not cover that.",
                                     total_tokens: super.total_tokens, covered: false)
      end
    end

    class CappedProvider < AI::FakeProvider
      def generate(*, **) = raise(AI::Provider::AllowanceExceeded, "402 from the upstream")
    end

    # The gate lets negatives through if they score close; coverage, not distance, decides correctness.
    test "a negative the model declined is not a false answer, however close it retrieved" do
      inside_gate = DocumentChunk.where(account: @account).first.content
      entries = [ { "question" => inside_gate, "answerable" => false } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                               provider: DecliningProvider.new)

      assert_empty report.false_answers, "the model said the sources do not cover it, and they did not"
      assert_in_delta 0.0, report.nearest_negative, 0.01, "the distance is still reported, it just does not decide"
    end

    # The mirror case: a model that refuses everything scores perfect but wrong.
    test "an answerable question the model declined is a false gap, not a retrieval miss" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                               provider: DecliningProvider.new)

      assert_equal 1, report.false_gaps.size
      assert_empty report.misses, "retrieval found the right document; generation is what refused"
      assert_equal 1, report.top_hits, "a false gap must not move the retrieval score"
    end

    # 429 after n calls; scoring tests 26 calls so retries are necessary.
    class RateLimitedProvider < AI::FakeProvider
      def initialize(refusals:, **)
        super(**)
        @remaining = refusals
      end

      def generate(*, **)
        return super if @remaining.zero?

        @remaining -= 1
        raise AI::Provider::TransientFailure, "429 from the upstream"
      end
    end

    # The harness runs inline with no job layer, so it must retry on 429 itself.
    test "a rate-limited question is asked again rather than losing the run" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries, pause: 0,
                                               provider: RateLimitedProvider.new(refusals: 2))

      assert_equal 1, report.covered, "the third attempt answered"
      assert_equal 0, report.capped
    end

    test "an upstream that never recovers gives up rather than retrying forever" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ] } ]

      assert_raises(AI::Provider::TransientFailure) do
        Actions::EvaluateGoldenSet.call(account: @account, entries: entries, pause: 0,
                                        provider: RateLimitedProvider.new(refusals: 99))
      end
    end

    # The harness must accept a candidate model to score it against the corpus.
    test "a candidate model is what the corpus gets scored against" do
      provider = AI::FakeProvider.new
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ] } ]

      Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                      provider: provider, model: "anthropic/claude-sonnet-5")

      assert_equal "anthropic/claude-sonnet-5", provider.requested_model
    end

    # A cap means no generation, so the gate verdict stands; it cannot be both answered and declined.
    test "a question that ran out of allowance is counted on neither side" do
      inside_gate = DocumentChunk.where(account: @account).first.content
      entries = [ { "question" => inside_gate, "answerable" => false },
                  { "question" => inside_gate, "expected" => [ "vouchers.md" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                               provider: CappedProvider.new)

      assert_empty report.false_answers
      assert_empty report.false_gaps
      assert_equal 2, report.capped, "an unscored question is reported, not silently dropped"
    end

    # When all questions cap, nothing is measured; the score must not read perfect despite perfect ratio.
    test "a run where everything capped has scored nothing, and does not read as perfect" do
      inside_gate = DocumentChunk.where(account: @account).first.content
      entries = [ { "question" => inside_gate, "answerable" => false },
                  { "question" => inside_gate, "expected" => [ "vouchers.md" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                               provider: CappedProvider.new)

      assert_equal 0, report.covered, "nothing was generated, so nothing was covered"
      assert_equal 0, report.declined, "nothing was generated, so nothing was declined"
    end

    test "the scored counts are what the correct answers are counted out of" do
      inside_gate = DocumentChunk.where(account: @account).first.content
      entries = [ { "question" => inside_gate, "answerable" => false },
                  { "question" => inside_gate, "expected" => [ "vouchers.md" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 1, report.covered, "FakeProvider answers, so the answerable one is covered"
      assert_equal 0, report.declined, "and the unanswerable one was answered anyway"
      assert_equal 1, report.false_answers.size
    end

    # Hit-at-k saturates on small corpora; rank still moves with chunker or model changes.
    test "reports where the expected document first appeared" do
      entries = [
        { "question" => "voucher expiry", "expected" => [ "vouchers.md" ] },
        { "question" => "payroll rules", "expected" => [ "payroll.md" ] }
      ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 1, report.top_hits, "the only document in the corpus must rank first"
      assert_in_delta 0.5, report.mrr, 0.001, "a miss contributes nothing to MRR"
    end

    # Coverage says the model answered; this verifies the answer was right, not just present.
    test "an answer missing the fact it was checked for is wrong, and still covered" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ], "answer_contains" => [ "45 days" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal [ "45 days" ], report.wrong_answers.first["missing"]
      assert_equal 0, report.verified
      assert_equal 1, report.covered, "the model answered; whether it was right is the other axis"
    end

    test "an answer carrying every fact it was checked for is verified" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ], "answer_contains" => [ "FAKE GROUNDED ANSWER" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 1, report.verified, "case is ignored, so a fact can be written the way its document writes it"
      assert_empty report.wrong_answers
    end

    # Unchecked questions land on neither side; counting them correct reports an unmeasured score.
    test "a question with nothing to check is neither verified nor wrong" do
      entries = [ { "question" => "voucher expiry", "expected" => [ "vouchers.md" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries)

      assert_equal 0, report.verified
      assert_empty report.wrong_answers
    end

    # Models write facts with their own typography; raw text comparison scores punctuation mismatches.
    class TypographicProvider < AI::FakeProvider
      def generate(*, **)
        AI::Provider::Generation.new(text: "The account moves to read\u2011only.",
                                     total_tokens: super.total_tokens, covered: true)
      end
    end

    test "a fact matches an answer that writes it with a different dash" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ], "answer_contains" => [ "read-only" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                               provider: TypographicProvider.new)

      assert_equal 1, report.verified
      assert_empty report.wrong_answers
    end

    # A capped question is not scored for correctness, since nothing was generated.
    test "a capped question is not scored for correctness" do
      entries = [ { "question" => DocumentChunk.where(account: @account).first.content,
                    "expected" => [ "vouchers.md" ], "answer_contains" => [ "30 days" ] } ]

      report = Actions::EvaluateGoldenSet.call(account: @account, entries: entries,
                                               provider: CappedProvider.new)

      assert_equal 0, report.verified
      assert_empty report.wrong_answers, "nothing was generated, so nothing was wrong"
    end
  end
end
