require "test_helper"

class TeamPageTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @owner = User.create!(email: "owner@neutro.test", password: "password123")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @owner, account: @account, role: :owner)
    Membership.create!(user: @member, account: @account, role: :member)
    host! "acme.example.com"
  end

  # Team is in the main nav for everyone, so it cannot be an admin-only page:
  # a member clicking it would be bounced to root with an error.
  test "any member can see who is in the organization" do
    sign_in @member

    get invitations_path

    assert_response :success
    assert_match "owner@neutro.test", @response.body
    assert_match "member@neutro.test", @response.body
  end

  test "a member is not offered the invite action" do
    sign_in @member

    get invitations_path

    assert_select "a[href=?]", new_invitation_path, count: 0
  end

  test "inviting is still owner and admin only" do
    sign_in @member

    get new_invitation_path

    assert_redirected_to root_path
  end

  test "an owner sees pending invitations and can invite" do
    Actions::InviteMember.call(account: @account, invited_by: @owner, email: "new@neutro.test", role: "member")
    sign_in @owner

    get invitations_path

    assert_response :success
    assert_match "new@neutro.test", @response.body
    assert_select "a[href=?]", new_invitation_path
  end
end
