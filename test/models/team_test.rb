require "test_helper"

class TeamTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @user = User.create!(email: "eng@neutro.test", password: "password123")
    Membership.create!(user: @user, account: @account, role: :member)
  end

  def document(team: nil)
    Document.create!(account: @account, uploaded_by: @user, team: team, title: "Vouchers",
                     source_filename: "vouchers-#{SecureRandom.hex(4)}.md", body: "Expiry is 30 days.",
                     checksum: SecureRandom.hex(8))
  end

  test "a team belongs to one organization and names itself once inside it" do
    Team.create!(account: @account, name: "Engineering")
    other = Account.create!(name: "Globex", subdomain: "globex")

    assert_not Team.new(account: @account, name: "Engineering").valid?
    assert Team.new(account: other, name: "Engineering").valid?
  end

  test "a document need not belong to a team" do
    assert_nil document.team_id
  end

  # Removing a team must not remove what it wrote. The documents outlive it,
  # unowned, and stay searchable throughout.
  test "closing a team leaves its documents in place and unowned" do
    engineering = Team.create!(account: @account, name: "Engineering")
    owned = document(team: engineering)

    assert_no_difference -> { Document.count } do
      engineering.destroy!
    end
    assert_nil owned.reload.team_id
  end

  test "a user joins teams inside the organizations they belong to" do
    engineering = Team.create!(account: @account, name: "Engineering")
    TeamMembership.create!(user: @user, team: engineering)

    assert_equal [ engineering ], @user.reload.teams.to_a
    assert_not TeamMembership.new(user: @user, team: engineering).valid?, "joining twice is one membership"
  end

  test "closing an organization takes its teams with it" do
    Team.create!(account: @account, name: "Engineering")

    assert_difference -> { Team.count }, -1 do
      @account.destroy!
    end
  end
end
