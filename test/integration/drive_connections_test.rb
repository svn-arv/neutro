require "test_helper"

class DriveConnectionsTest < ActionDispatch::IntegrationTest
  # Keyed by folder id, so browsing into a subfolder shows that folder rather than
  # the same list again.
  class FakeDriveClient
    def initialize(folders)
      @folders = folders
    end

    def list(folder_id) = @folders.fetch(folder_id, {})[:files] || []

    def folder(folder_id)
      found = @folders.fetch(folder_id)
      { "id" => folder_id, "name" => found[:name], "parents" => Array(found[:parent]) }
    end

    def content_for(_file) = "# Runbook\nRestart it."
  end

  FOLDER_LINK = "https://drive.google.com/drive/folders/1AbC-dEf_123".freeze

  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @admin = User.create!(email: "admin@neutro.test", password: "password123")
    Membership.create!(user: @admin, account: @account, role: :admin)
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)
    host! "acme.example.com"
  end

  def connect!
    DriveConnection.create!(account: @account, connected_by: @admin, refresh_token: "grant-fixture",
                            folder_id: "1AbC-dEf_123", folder_name: "Handbook")
  end

  def with_drive(folders)
    client = FakeDriveClient.new(folders)
    stub_singleton(Drive::Client, :new, ->(**) { client }) { yield }
  end

  def with_folder(files, &block)
    with_drive({ "1AbC-dEf_123" => { name: "Handbook", files: files } }, &block)
  end

  def browsable
    { "1AbC-dEf_123" => { name: "Handbook", files: [ drive_file("2PoliciesFolder", "Policies", Drive::File::FOLDER) ] },
      "2PoliciesFolder" => { name: "Policies", parent: "1AbC-dEf_123",
                             files: [ drive_file("3", "leave.md", "text/markdown") ] } }
  end

  def drive_file(id, name, mime_type) = Drive::File.new("id" => id, "name" => name, "mimeType" => mime_type)

  # The folder becomes readable by the whole organization, so it is an account-wide
  # scope like a setting, not a personal upload.
  test "a member cannot connect a folder for the whole organization" do
    sign_in @member

    post drive_path, params: { folder: FOLDER_LINK }

    assert_nil @account.reload.drive_connection
  end

  test "a link that is not a Drive folder is refused rather than guessed at" do
    sign_in @admin

    post drive_path, params: { folder: "https://example.com/not-drive" }

    assert_redirected_to drive_path
    assert_nil @account.reload.drive_connection
  end

  # Read-only, asked for separately from signing in, so nobody grants Drive access
  # by logging in.
  test "connecting asks Google for read-only access and imports nothing yet" do
    sign_in @admin

    post drive_path, params: { folder: FOLDER_LINK }

    assert_match %r{\Ahttps://accounts\.google\.com/}, @response.redirect_url
    assert_match "drive.readonly", @response.redirect_url
    assert_equal 0, @account.documents.count
  end

  # The requirement the whole feature turns on: you see the list first.
  test "the folder's contents are listed before anything is imported" do
    sign_in @admin
    connect!
    files = [ drive_file("1", "Onboarding", Drive::File::DOCUMENT),
              drive_file("2", "Budget", "application/vnd.google-apps.spreadsheet") ]

    with_folder(files) { get drive_path }

    assert_response :success
    assert_match "Onboarding", @response.body
    assert_match "Budget", @response.body
    assert_equal 0, @account.documents.count
  end

  test "confirming the listing is what imports it" do
    sign_in @admin
    connect!
    files = [ drive_file("1", "runbook.md", "text/markdown") ]

    perform_enqueued_jobs(only: ImportDriveFolderJob) do
      with_folder(files) { post drive_import_path }
    end

    assert_equal %w[drive/1/runbook.md], @account.documents.pluck(:source_filename)
  end

  # Browsing needs the grant before it can show anything, so connecting with no
  # folder chosen starts at the root of the connector's Drive.
  test "connecting without a pasted link still asks Google for access" do
    sign_in @admin

    post drive_path

    assert_match %r{\Ahttps://accounts\.google\.com/}, @response.redirect_url
  end

  test "browsing into a subfolder lists that folder instead of the one above it" do
    sign_in @admin
    connect!

    with_drive(browsable) { get drive_path(in: "2PoliciesFolder") }

    assert_response :success
    assert_match "leave.md", @response.body
    assert_equal 0, @account.documents.count
  end

  # Browsing runs on the connector's grant, so letting a member steer it would walk
  # out of the connected folder and read their whole Drive.
  test "a member cannot browse past the folder that was connected" do
    sign_in @member
    connect!

    with_drive(browsable) { get drive_path(in: "2PoliciesFolder") }

    assert_response :success
    assert_no_match "leave.md", @response.body
    assert_no_match "Up one folder", @response.body
  end

  # The folder on screen is the one that gets imported, so browsing and choosing
  # are the same act and there is no third step to forget.
  test "importing takes the folder being looked at, not the one connected first" do
    sign_in @admin
    connect!

    with_drive(browsable) { post drive_import_path, params: { folder_id: "2PoliciesFolder" } }

    connection = @account.drive_connection.reload
    assert_equal "2PoliciesFolder", connection.folder_id
    assert_equal "Policies", connection.folder_name
  end

  test "a member cannot import the connected folder either" do
    sign_in @member
    connect!

    assert_no_enqueued_jobs(only: ImportDriveFolderJob) { post drive_import_path }
  end

  test "disconnecting drops the scope but leaves what was already imported" do
    sign_in @admin
    connect!
    Document.create!(account: @account, uploaded_by: @admin, title: "Runbook", body: "x",
                     source_filename: "drive/1/runbook.md", checksum: "c1")

    delete drive_path

    assert_nil @account.reload.drive_connection
    assert_equal 1, @account.documents.count
  end
end
