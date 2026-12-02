require "test_helper"

class SearchTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)

    doc = Actions::UploadDocument.call(account: @account, uploaded_by: @member,
                                       filename: "vouchers.md",
                                       content: "# Vouchers\n\nVoucher expiry is 30 days.")
    Actions::EmbedDocument.call(document: doc)

    other_account = Account.create!(name: "Beta", subdomain: "beta")
    other_user = User.create!(email: "beta@neutro.test", password: "password123")
    other_doc = Actions::UploadDocument.call(account: other_account, uploaded_by: other_user,
                                             filename: "secret.md",
                                             content: "# Beta Secret Playbook\n\nVoucher expiry is 30 days.")
    Actions::EmbedDocument.call(document: other_doc)

    sign_in @member
    host! "acme.example.com"
  end

  test "search returns cited results from this account only" do
    get search_path, params: { q: "voucher expiry" }

    assert_response :success
    assert_match "Vouchers", @response.body
    assert_match "expiry is 30 days", @response.body
    assert_no_match "Beta Secret Playbook", @response.body
  end

  test "a blank query renders the search page without results" do
    get search_path

    assert_response :success
    assert_match "Search", @response.body
  end
end
