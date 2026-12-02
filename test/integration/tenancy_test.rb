require "test_helper"

class TenancyTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :owner)
    @outsider = User.create!(email: "outsider@neutro.test", password: "password123")
  end

  test "a member sees the app on their subdomain" do
    sign_in @member
    host! "acme.example.com"

    get root_path

    assert_response :success
    assert_match "Acme", @response.body
  end

  test "a signed-in non-member is bounced to the apex" do
    sign_in @outsider
    host! "acme.example.com"

    get root_path

    assert_redirected_to "http://example.com/"
  end

  test "an unknown subdomain bounces to the apex" do
    sign_in @member
    host! "ghost.example.com"

    get root_path

    assert_redirected_to "http://example.com/"
  end

  test "unauthenticated visitor on a tenant host is sent to sign-in" do
    host! "acme.example.com"

    get root_path

    assert_redirected_to new_user_session_path
  end
end
