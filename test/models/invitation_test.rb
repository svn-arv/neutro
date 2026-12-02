require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @inviter = User.create!(email: "owner@neutro.test", password: "password123")
  end

  def build_invitation(overrides = {})
    Invitation.new({ account: @account, invited_by: @inviter, email: "new@neutro.test", role: :member }.merge(overrides))
  end

  test "valid with account, inviter, email, and role" do
    assert build_invitation.valid?
  end

  test "generates a token on create" do
    invitation = build_invitation
    invitation.save!
    assert invitation.token.present?
  end

  test "normalizes email" do
    invitation = build_invitation(email: "  NEW@Neutro.Test ")
    invitation.save!
    assert_equal "new@neutro.test", invitation.email
  end

  test "rejects malformed email and owner role" do
    assert_not build_invitation(email: "not-an-email").valid?
    assert_not build_invitation(role: :owner).valid?
  end

  test "one pending invitation per email per account" do
    build_invitation.save!
    assert_not build_invitation.valid?
  end

  test "accepted invitation frees the email for a new invite" do
    build_invitation(email: "again@neutro.test").tap { |i| i.save!; i.update!(accepted_at: Time.current) }
    assert build_invitation(email: "again@neutro.test").valid?
  end

  test "pending scope excludes accepted invitations" do
    pending = build_invitation
    pending.save!
    accepted = build_invitation(email: "done@neutro.test")
    accepted.save!
    accepted.update!(accepted_at: Time.current)

    assert_includes Invitation.pending, pending
    assert_not_includes Invitation.pending, accepted
  end
end
