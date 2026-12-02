require "test_helper"

module Actions
  class AcceptInvitationTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @inviter = User.create!(email: "owner@neutro.test", password: "password123")
      @invitee = User.create!(email: "new@neutro.test", password: "password123")
      @invitation = Invitation.create!(account: @account, invited_by: @inviter, email: @invitee.email, role: :admin)
    end

    test "creates a membership with the invited role and marks acceptance" do
      Actions::AcceptInvitation.call(invitation: @invitation, user: @invitee)

      membership = @invitee.memberships.sole
      assert_equal @account, membership.account
      assert membership.admin?
      assert @invitation.reload.accepted_at.present?
    end

    test "rejects a user whose email does not match the invitation" do
      interloper = User.create!(email: "someone-else@neutro.test", password: "password123")

      result = Actions::AcceptInvitation.call(invitation: @invitation, user: interloper)

      assert result.errors.any?
      assert_equal 0, interloper.memberships.count
      assert_nil @invitation.reload.accepted_at
    end

    test "is idempotent for an existing member" do
      Membership.create!(user: @invitee, account: @account, role: :member)

      Actions::AcceptInvitation.call(invitation: @invitation, user: @invitee)

      assert_equal 1, @invitee.memberships.count
      assert @invitee.memberships.sole.member?, "existing role must not be overwritten"
      assert @invitation.reload.accepted_at.present?
    end
  end
end
