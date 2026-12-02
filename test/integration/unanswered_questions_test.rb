require "test_helper"

class UnansweredQuestionsTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @owner = User.create!(email: "owner@neutro.test", password: "password123")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @owner, account: @account, role: :owner)
    Membership.create!(user: @member, account: @account, role: :member)
    host! "acme.example.com"
  end

  test "an admin sees what the corpus failed to answer, most asked first" do
    2.times { record("what is the notice period") }
    record("where is the design system")
    sign_in @owner

    get unanswered_path

    assert_response :success
    assert_match "what is the notice period", @response.body
    assert_match "where is the design system", @response.body
    assert_operator @response.body.index("what is the notice period"),
                    :<, @response.body.index("where is the design system")
  end

  # Count and date are computed aggregates; rendering them is the test.
  test "an unanswered question shows how often it was asked and when it was last asked" do
    2.times { record("what is the notice period") }
    sign_in @owner

    get unanswered_path

    assert_response :success
    assert_select "#unanswered li", count: 1
    assert_match "2 asks", @response.body
    assert_match I18n.l(Date.current, format: "%-d %B"), @response.body
  end

  # Only admins see org questions; members cannot read teammates' queries.
  test "a member cannot open the unanswered questions page" do
    record("what is the notice period")
    sign_in @member

    get unanswered_path

    assert_redirected_to root_path
  end

  test "a member is not offered the link" do
    sign_in @member

    get ask_path

    assert_select "a[href=?]", unanswered_path, count: 0
  end

  test "an admin is offered the link" do
    sign_in @owner

    get ask_path

    assert_select "a[href=?]", unanswered_path
  end

  test "another organization's unanswered questions never appear" do
    other = Account.create!(name: "Globex", subdomain: "globex")
    record("where is the deployment runbook", account: other)
    sign_in @owner

    get unanswered_path

    assert_response :success
    assert_no_match "where is the deployment runbook", @response.body
  end

  private

  def record(question, account: @account)
    Actions::RecordQuery.call(account: account, user: @member, question: question,
                              retrieval_confidence: 0.9, answered: false)
  end
end
