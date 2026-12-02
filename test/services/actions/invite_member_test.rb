require "test_helper"

module Actions
  class InviteMemberTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @owner = User.create!(email: "owner@neutro.test", password: "password123")
    end

    test "creates a pending invitation from the inviter" do
      invitation = Actions::InviteMember.call(account: @account, invited_by: @owner, email: "new@neutro.test", role: "member")

      assert invitation.persisted?
      assert_equal @account, invitation.account
      assert_equal @owner, invitation.invited_by
      assert_nil invitation.accepted_at
    end

    test "invalid email returns the record with errors" do
      invitation = Actions::InviteMember.call(account: @account, invited_by: @owner, email: "nope", role: "member")

      assert_not invitation.persisted?
      assert invitation.errors[:email].any?
    end
  end
end
