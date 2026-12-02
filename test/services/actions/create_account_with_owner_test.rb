require "test_helper"

module Actions
  class CreateAccountWithOwnerTest < ActiveSupport::TestCase
    setup do
      @owner = User.create!(email: "founder@neutro.test", password: "password123")
    end

    test "creates the account with an owner membership" do
      account = Actions::CreateAccountWithOwner.call(owner: @owner, name: "Acme", subdomain: "acme")

      assert account.persisted?
      membership = account.memberships.sole
      assert_equal @owner, membership.user
      assert membership.owner?
    end

    test "taken subdomain creates nothing and surfaces errors" do
      Account.create!(name: "Taken", subdomain: "acme")

      account = Actions::CreateAccountWithOwner.call(owner: @owner, name: "Acme", subdomain: "acme")

      assert_not account.persisted?
      assert_equal 0, Membership.count
      assert account.errors[:subdomain].any?
    end
  end
end
