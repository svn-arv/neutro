require "test_helper"

class DriveConnectionTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @user = User.create!(email: "connector@neutro.test", password: "password123")
  end

  def valid_attributes(overrides = {})
    { account: @account, connected_by: @user, refresh_token: DRIVE_GRANT_FIXTURE,
      folder_id: "1abc", folder_name: "Handbook" }.merge(overrides)
  end

  # Grants read access to the connector's Drive. Deliberately not a real token shape.
  DRIVE_GRANT_FIXTURE = "drive-grant-fixture".freeze

  test "the refresh token is unreadable in the column that stores it" do
    connection = DriveConnection.create!(valid_attributes)
    stored = DriveConnection.connection.select_value(
      DriveConnection.sanitize_sql([ "SELECT refresh_token FROM drive_connections WHERE id = ?", connection.id ])
    )

    assert_not_equal DRIVE_GRANT_FIXTURE, stored
    assert_no_match(/grant-fixture/, stored.to_s)
    assert_equal DRIVE_GRANT_FIXTURE, connection.reload.refresh_token
  end

  # The chosen folder is the whole scope, so a second connection would widen it
  # without anyone deciding to.
  test "an account cannot hold a second connection" do
    DriveConnection.create!(valid_attributes)
    second = DriveConnection.new(valid_attributes(folder_id: "2def", folder_name: "Payroll"))

    assert_not second.valid?
  end

  test "reconnecting to a different folder replaces the scope rather than adding one" do
    connection = DriveConnection.create!(valid_attributes)
    connection.update!(folder_id: "2def", folder_name: "Payroll")

    assert_equal 1, DriveConnection.where(account: @account).count
    assert_equal "Payroll", @account.reload.drive_connection.folder_name
  end
end
