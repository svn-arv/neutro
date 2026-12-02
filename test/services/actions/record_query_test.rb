require "test_helper"

module Actions
  class RecordQueryTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @user = User.create!(email: "asker@neutro.test", password: "password123")
    end

    # Distance is the table's point; nothing else stores retrieval score.
    test "records what retrieval scored, which nothing else keeps" do
      query = Actions::RecordQuery.call(account: @account, user: @user,
                                        question: "how many days of annual leave",
                                        retrieval_confidence: 0.322, answered: true)

      assert_equal "how many days of annual leave", query.question
      assert_in_delta 0.322, query.retrieval_confidence, 0.0001
      assert_equal @account, query.account
      assert_equal @user, query.user
      assert query.answered
    end

    # No documents: no distance to record. Real gap is interesting kind; store not raise.
    test "a question that retrieved nothing still records" do
      query = Actions::RecordQuery.call(account: @account, user: @user,
                                        question: "anything at all",
                                        retrieval_confidence: nil, answered: false)

      assert_nil query.retrieval_confidence
      assert_not query.answered
    end

    # Separate table so deleted conversation doesn't erase evidence of unanswered question.
    test "a query outlives the conversation that produced it" do
      conversation = Conversation.open(account: @account, user: @user, question: "voucher expiry")
      query = Actions::RecordQuery.call(account: @account, user: @user, question: "voucher expiry",
                                        retrieval_confidence: 0.1, answered: true)

      conversation.destroy!

      assert query.reload.persisted?
    end

    # Outlives asker; unanswered questions worth most when they depart.
    test "a departing asker leaves the query behind" do
      query = Actions::RecordQuery.call(account: @account, user: @user, question: "notice period",
                                        retrieval_confidence: 0.339, answered: true)

      @user.destroy!

      assert_nil query.reload.user_id
      assert_equal "notice period", query.question
    end
  end
end
