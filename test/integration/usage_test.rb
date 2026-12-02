require "test_helper"

class UsageTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)
    sign_in @member
    host! "acme.example.com"
  end

  test "this month's metered tokens are shown to the org" do
    Actions::RecordUsage.call(account: @account, embedding_tokens: 1_200)
    Actions::RecordUsage.call(account: @account, generation_tokens: 340)

    get usage_path

    assert_response :success
    assert_match "1,200", @response.body
    assert_match "340", @response.body
  end

  # Usage is billing data. It follows the same account scoping as everything
  # else, so another org's tokens must never appear in these totals.
  test "another organization's usage never appears" do
    other = Account.create!(name: "Globex", subdomain: "globex")
    Actions::RecordUsage.call(account: other, embedding_tokens: 999_111)

    get usage_path

    assert_response :success
    assert_no_match "999,111", @response.body
  end

  # Seeing your own consumption is the whole point of the page now that nothing
  # in the app refuses a question: the upstream key is what stops one.
  test "today's questions are shown" do
    Actions::RecordUsage.call(account: @account, questions: 7)

    get usage_path

    assert_response :success
    assert_select "#questions-today", text: "7"
  end

  test "no ceiling is claimed, because the app enforces none" do
    Actions::RecordUsage.call(account: @account, questions: 7)

    get usage_path

    assert_response :success
    assert_no_match(/of \d/, @response.body)
  end

  # ProvisionAccountKey is built but nothing calls it yet, so most accounts still
  # answer on the deployment's key. Telling them the spend is theirs alone is a lie
  # until that changes, and telling a provisioned account the reverse is one after.
  test "the wording depends on whose key answers" do
    get usage_path
    assert_match "shared with every organization", @response.body

    @account.update!(ai_api_key: "provisioned-for-this-account")
    get usage_path

    assert_no_match "shared with every organization", @response.body
    assert_match "its own upstream key", @response.body
  end

  # Everything else on this page resets monthly and says so. Folding yesterday's
  # questions into this number would report a spent day on a full morning.
  test "yesterday's questions are not in today's figure" do
    travel_to 1.day.ago do
      Actions::RecordUsage.call(account: @account, questions: 4)
    end

    get usage_path

    assert_response :success
    assert_select "#questions-today", text: "0"
  end

  test "an organization with no usage yet reads zero rather than breaking" do
    get usage_path

    assert_response :success
    assert_match "0", @response.body
  end
end
