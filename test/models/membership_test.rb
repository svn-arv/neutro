require "test_helper"

class MembershipTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "member@neutro.test", password: "password123")
    @account = Account.create!(name: "Acme", subdomain: "acme")
  end

  test "valid with user, account, and role" do
    assert Membership.new(user: @user, account: @account, role: :member).valid?
  end

  test "roles are owner, admin, and member" do
    assert_equal %w[owner admin member], Membership.roles.keys
    assert_not Membership.new(user: @user, account: @account, role: :superuser).valid?
  end

  test "a user can join an account only once" do
    Membership.create!(user: @user, account: @account, role: :member)
    assert_not Membership.new(user: @user, account: @account, role: :admin).valid?
  end

  test "user reaches accounts through memberships" do
    Membership.create!(user: @user, account: @account, role: :owner)
    assert_includes @user.accounts, @account
  end
end
