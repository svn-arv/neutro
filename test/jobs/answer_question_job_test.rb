require "test_helper"

class AnswerQuestionJobTest < ActiveJob::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @user = User.create!(email: "asker@neutro.test", password: "password123")
    @conversation = Conversation.open(account: @account, user: @user, question: "what expires?")
    @answer = Actions::RecordQuestion.call(conversation: @conversation, question: "what expires?")
  end

  def rate_limited(&block)
    stub_singleton(Actions::AnswerQuestion, :call,
                   ->(**) { raise AI::Provider::TransientFailure, "429 from the upstream" }, &block)
  end

  # Shared upstream rate-limits affect one tenant from another's burst. Requeuing
  # on 429 preserves the question for retry.
  test "a rate-limited answer is queued again rather than failed" do
    rate_limited do
      assert_enqueued_with(job: AnswerQuestionJob) { AnswerQuestionJob.perform_now(@answer) }
    end

    assert_predicate @answer.reload, :pending?
  end

  # Pending answers hold a unique index and disable the composer. Abandoned jobs
  # would leave conversations locked.
  test "an answer that never comes back is settled, not left pending forever" do
    rate_limited do
      perform_enqueued_jobs { AnswerQuestionJob.perform_now(@answer) }
    end

    assert_predicate @answer.reload, :failed?
  end
end
