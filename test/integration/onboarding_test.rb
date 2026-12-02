require "test_helper"

class OnboardingTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "founder@neutro.test", password: "password123")
  end

  test "apex root requires authentication" do
    get root_path
    assert_redirected_to new_user_session_path
  end

  test "apex root lists the user's organizations with subdomain links" do
    account = Account.create!(name: "Acme", subdomain: "acme")
    Membership.create!(user: @user, account: account, role: :owner)
    sign_in @user

    get root_path

    assert_response :success
    assert_match "Acme", @response.body
    assert_match "http://acme.example.com", @response.body
  end

  test "creating an organization lands on its subdomain" do
    sign_in @user

    assert_difference -> { Account.count } => 1, -> { Membership.count } => 1 do
      post accounts_path, params: { account: { name: "New Co", subdomain: "newco" } }
    end

    assert_redirected_to "http://newco.example.com/"
    assert Account.find_by(subdomain: "newco").memberships.sole.owner?
  end

  test "a rejected subdomain re-renders the form with errors" do
    sign_in @user

    assert_no_difference -> { Account.count } do
      post accounts_path, params: { account: { name: "Bad", subdomain: "www" } }
    end

    assert_response :unprocessable_entity
    assert_match "reserved", @response.body
  end

  test "signing up creates the organization and lands on its subdomain" do
    assert_difference -> { User.count } => 1, -> { Account.count } => 1, -> { Membership.count } => 1 do
      post user_registration_path, params: {
        user: { email: "new@neutro.test", password: "password123", password_confirmation: "password123" },
        account: { name: "New Co", subdomain: "newco" }
      }
    end

    assert_redirected_to "http://newco.example.com/"
    assert Account.find_by(subdomain: "newco").memberships.sole.owner?
  end

  # A user with no organization has nowhere to sign in, so failed signup must delete both.
  test "a taken subdomain creates neither the user nor the organization" do
    Account.create!(name: "Acme", subdomain: "acme")

    assert_no_difference [ "User.count", "Account.count" ] do
      post user_registration_path, params: {
        user: { email: "new@neutro.test", password: "password123", password_confirmation: "password123" },
        account: { name: "Clash", subdomain: "acme" }
      }
    end

    assert_response :unprocessable_entity
    assert_match(/taken/i, @response.body)
  end

  def google_auth(email:, uid: "google-uid-1", verified: true)
    OmniAuth::AuthHash.new(provider: "google_oauth2", uid: uid,
                           info: { email: email, email_verified: verified })
  end

  def sign_in_with_google(**options)
    OmniAuth.config.mock_auth[:google_oauth2] = google_auth(**options)
    post user_google_oauth2_omniauth_authorize_path
    follow_redirect!
  end

  # Google signup has no form for organization fields, so it lands on the create page.
  test "a first Google sign-in creates the user and sends them to name their organization" do
    assert_difference -> { User.count } => 1 do
      assert_no_difference -> { Account.count } do
        sign_in_with_google(email: "google@neutro.test")
      end
    end

    assert_redirected_to new_account_path
    assert_equal "google_oauth2", User.find_by(email: "google@neutro.test").provider
  end

  test "a returning Google user is matched on uid, not email" do
    returning = User.create!(email: "google@neutro.test", password: "password123",
                             provider: "google_oauth2", uid: "google-uid-1")
    account = Account.create!(name: "Acme", subdomain: "acme")
    Membership.create!(user: returning, account: account, role: :owner)

    assert_no_difference -> { User.count } do
      sign_in_with_google(email: "google@neutro.test")
    end

    assert_redirected_to root_path
  end

  # Matching on email alone would give the new hire the previous holder's team and conversations.
  test "a Google address reassigned to a different identity cannot inherit the account" do
    User.create!(email: "finance@neutro.test", password: "password123",
                 provider: "google_oauth2", uid: "google-uid-1")

    assert_no_difference -> { User.count } do
      sign_in_with_google(email: "finance@neutro.test", uid: "google-uid-2")
    end

    assert_redirected_to new_user_session_path
  end

  # Password accounts are self-asserted; linking to Google would give the real owner a compromised account.
  test "a Google sign-in does not adopt an existing password account" do
    assert_no_difference -> { User.count } do
      sign_in_with_google(email: @user.email)
    end

    assert_redirected_to new_user_session_path
  end

  test "an unverified Google email is refused" do
    assert_no_difference -> { User.count } do
      sign_in_with_google(email: "google@neutro.test", verified: false)
    end

    assert_redirected_to new_user_session_path
  end
end
