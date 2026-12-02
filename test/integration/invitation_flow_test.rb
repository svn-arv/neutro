require "test_helper"

class InvitationFlowTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @owner = User.create!(email: "owner@neutro.test", password: "password123")
    Membership.create!(user: @owner, account: @account, role: :owner)
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)
  end

  test "an owner invites a teammate" do
    sign_in @owner
    host! "acme.example.com"

    assert_difference -> { Invitation.count } => 1 do
      post invitations_path, params: { invitation: { email: "new@neutro.test", role: "member" } }
    end

    follow_redirect!
    assert_match "new@neutro.test", @response.body
  end

  test "a plain member cannot invite" do
    sign_in @member
    host! "acme.example.com"

    assert_no_difference -> { Invitation.count } do
      post invitations_path, params: { invitation: { email: "new@neutro.test", role: "member" } }
    end

    assert_redirected_to root_path
  end

  test "an invitee accepts and joins the organization" do
    invitation = Invitation.create!(account: @account, invited_by: @owner, email: "new@neutro.test", role: :member)
    invitee = User.create!(email: "new@neutro.test", password: "password123")
    sign_in invitee

    get accept_invitation_path(invitation.token)
    assert_response :success
    assert_match "Acme", @response.body

    assert_difference -> { Membership.count } => 1 do
      post accept_invitation_path(invitation.token)
    end

    assert_redirected_to "http://acme.example.com/"
    assert invitation.reload.accepted_at.present?
  end

  test "a signed-in user with a different email cannot accept" do
    invitation = Invitation.create!(account: @account, invited_by: @owner, email: "new@neutro.test", role: :member)
    interloper = User.create!(email: "interloper@neutro.test", password: "password123")
    sign_in interloper

    assert_no_difference -> { Membership.count } do
      post accept_invitation_path(invitation.token)
    end

    assert_redirected_to accept_invitation_path(invitation.token)
    assert_nil invitation.reload.accepted_at
  end

  test "a bad or used token is not found" do
    invitee = User.create!(email: "new@neutro.test", password: "password123")
    sign_in invitee

    get accept_invitation_path("no-such-token")

    assert_response :not_found
  end

  # Registration must not create a team for them; they should join only the invited org.
  test "an invitee registering through the link joins without getting a team of their own" do
    invitation = Invitation.create!(account: @account, invited_by: @owner, email: "new@neutro.test", role: :member)

    get accept_invitation_path(invitation.token)
    assert_redirected_to new_user_session_path

    assert_no_difference -> { Account.count } do
      assert_difference -> { User.count } => 1 do
        post user_registration_path, params: {
          user: { email: "new@neutro.test", password: "password123", password_confirmation: "password123" }
        }
      end
    end

    assert_redirected_to accept_invitation_path(invitation.token)

    assert_difference -> { Membership.count } => 1 do
      post accept_invitation_path(invitation.token)
    end
  end
end
