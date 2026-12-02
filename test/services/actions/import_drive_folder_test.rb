require "test_helper"

module Actions
  class ImportDriveFolderTest < ActiveSupport::TestCase
    # Implements the two methods the import calls, rather than subclassing the real
    # client to blank out its HTTP.
    class FakeDriveClient
      def initialize(files:, contents: {})
        @files = files
        @contents = contents
      end

      def list(_folder_id) = @files

      def content_for(file)
        @contents.fetch(file.id) { raise Drive::Client::FileFailure, "Drive 404" }
      end
    end

    # The grant itself has stopped working, so every file fails the same way. Its
    # own class because a flag on the fake above would read as one bad file.
    class ExpiredGrantClient
      def initialize(files)
        @files = files
      end

      def list(_folder_id) = @files

      def content_for(_file) = raise(Drive::Client::SignInFailure, "Drive refused the grant (401)")
    end

    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @connector = User.create!(email: "connector@neutro.test", password: "password123")
      @connection = DriveConnection.create!(account: @account, connected_by: @connector,
                                            refresh_token: "grant-fixture", folder_id: "1folder",
                                            folder_name: "Handbook")
    end

    def drive_file(id, name, mime_type) = Drive::File.new("id" => id, "name" => name, "mimeType" => mime_type)

    def importing(files:, contents: {})
      client = FakeDriveClient.new(files: files, contents: contents)
      stub_singleton(Drive::Client, :new, ->(**) { client }) { yield }
    end

    test "the folder's readable files become documents" do
      files = [ drive_file("1", "Onboarding", Drive::File::DOCUMENT),
                drive_file("2", "runbook.md", "text/markdown") ]
      contents = { "1" => "# Onboarding\nStart here.", "2" => "# Runbook\nRestart it." }

      documents = importing(files: files, contents: contents) do
        Actions::ImportDriveFolder.call(connection: @connection)
      end

      assert_equal 2, documents.size
      assert_equal %w[Onboarding Runbook], @account.documents.order(:title).pluck(:title)
    end

    # Whoever connected the folder vouched for it, so the documents are theirs.
    test "documents are attributed to whoever connected the folder" do
      importing(files: [ drive_file("1", "runbook.md", "text/markdown") ], contents: { "1" => "# Runbook" }) do
        Actions::ImportDriveFolder.call(connection: @connection)
      end

      assert_equal @connector, @account.documents.sole.uploaded_by
    end

    test "types the app cannot read are left out rather than failing the import" do
      files = [ drive_file("1", "runbook.md", "text/markdown"),
                drive_file("2", "Budget", "application/vnd.google-apps.spreadsheet"),
                drive_file("3", "Archive", Drive::File::FOLDER) ]

      documents = importing(files: files, contents: { "1" => "# Runbook" }) do
        Actions::ImportDriveFolder.call(connection: @connection)
      end

      assert_equal 1, documents.size
      assert_equal %w[drive/1/runbook.md], @account.documents.pluck(:source_filename)
    end

    # Matches ImportArchive: one bad file does not cost you the other thirty.
    test "a file Drive will not hand over does not abandon the rest" do
      files = [ drive_file("1", "runbook.md", "text/markdown"), drive_file("2", "gone.md", "text/markdown") ]

      documents = importing(files: files, contents: { "1" => "# Runbook" }) do
        Actions::ImportDriveFolder.call(connection: @connection)
      end

      assert_equal 1, documents.size
      assert_equal "Runbook", @account.documents.sole.title
    end

    # Skipping per file would turn a dead grant into an import that finishes having
    # done nothing, with only a log line to say so.
    test "a grant Google no longer honours stops the import instead of skipping every file" do
      client = ExpiredGrantClient.new([ drive_file("1", "runbook.md", "text/markdown") ])

      assert_raises(Drive::Client::SignInFailure) do
        stub_singleton(Drive::Client, :new, ->(**) { client }) do
          Actions::ImportDriveFolder.call(connection: @connection)
        end
      end

      assert_equal 0, @account.documents.count
    end

    # Re-importing is how a folder is brought up to date, so unchanged files must
    # not re-embed or bump the version.
    test "re-importing unchanged content changes nothing" do
      files = [ drive_file("1", "runbook.md", "text/markdown") ]

      2.times do
        importing(files: files, contents: { "1" => "# Runbook" }) do
          Actions::ImportDriveFolder.call(connection: @connection)
        end
      end

      assert_equal 1, @account.documents.count
      assert_equal 1, @account.documents.sole.version
    end

    test "an edited file comes back as a new version of the same document" do
      files = [ drive_file("1", "runbook.md", "text/markdown") ]

      importing(files: files, contents: { "1" => "# Runbook\nOld." }) do
        Actions::ImportDriveFolder.call(connection: @connection)
      end
      importing(files: files, contents: { "1" => "# Runbook\nNew." }) do
        Actions::ImportDriveFolder.call(connection: @connection)
      end

      document = @account.documents.sole
      assert_equal 2, document.version
      assert_equal "# Runbook\nNew.", document.body
    end
  end
end
