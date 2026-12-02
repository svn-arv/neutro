require "test_helper"

class QueryTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @user = User.create!(email: "asker@neutro.test", password: "password123")
    Membership.create!(user: @user, account: @account, role: :member)
  end

  # Backlog order matters; top question must be the one most people needed.
  test "gaps rank by how many times a question was asked" do
    3.times { record("what is the notice period") }
    record("where is the design system")

    gaps = @account.queries.gaps

    assert_equal [ "what is the notice period", "where is the design system" ], gaps.map(&:question)
    assert_equal [ 3, 1 ], gaps.map(&:times_asked)
  end

  # Case/space differences are one gap; counting apart splits the ranking signal.
  test "questions differing only in case or surrounding space are one gap" do
    record("Notice period?")
    record("  notice period?  ")

    gaps = @account.queries.gaps

    assert_equal 1, gaps.length
    assert_equal 2, gaps.first.times_asked
  end

  # Answered means corpus covered it; capped records as answered (allowance, not coverage).
  test "answered questions are not gaps" do
    record("what is the notice period", answered: true)

    assert_empty @account.queries.gaps
  end

  test "another organization's gaps never appear" do
    other = Account.create!(name: "Globex", subdomain: "globex")
    record("where is the deployment runbook", account: other)

    assert_empty @account.queries.gaps
  end

  # Distance tells gap type: close match failed vs. nothing near exists.
  test "a gap carries when it was last asked and how close the corpus got" do
    record("where is the design system", retrieval_confidence: 0.82)
    record("where is the design system", retrieval_confidence: 0.71)

    gap = @account.queries.gaps.first

    assert_in_delta 0.71, gap.nearest_chunk_distance, 0.001
    assert_equal Query.maximum(:created_at).to_i, gap.last_asked_at.to_i
  end

  # Null distance is stronger gap signal than far chunk or missing measurement.
  test "a gap where retrieval returned nothing carries no distance" do
    record("what is the pet policy", retrieval_confidence: nil)

    assert_nil @account.queries.gaps.first.nearest_chunk_distance
  end

  # Distance distinguishes three gap types: write doc, fix doc, unreachable.
  test "a gap says which kind of missing it is" do
    record("where is the design system", retrieval_confidence: 0.9)
    record("what is the notice period", retrieval_confidence: 0.4)
    record("what is the pet policy", retrieval_confidence: nil)

    kinds = @account.queries.gaps.to_h { |gap| [ gap.question, gap.shortfall ] }

    assert_equal :nothing_close, kinds["where is the design system"]
    assert_equal :not_covered, kinds["what is the notice period"]
    assert_equal :nothing_retrieved, kinds["what is the pet policy"]
  end

  private

  def record(question, answered: false, retrieval_confidence: 0.9, account: @account)
    Actions::RecordQuery.call(account: account, user: @user, question: question,
                              retrieval_confidence: retrieval_confidence, answered: answered)
  end
end
