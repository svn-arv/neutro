require "test_helper"

module Drive
  class ClientTest < ActiveSupport::TestCase
    FOLDER_ID = "1AbC-dEf_123".freeze

    # The folder is chosen by pasting its link, so the link is the input that has
    # to survive every shape Drive puts in the address bar.
    test "a pasted folder link yields the folder id" do
      assert_equal FOLDER_ID, Drive::Client.folder_id_from("https://drive.google.com/drive/folders/#{FOLDER_ID}")
    end

    test "a share suffix and an account prefix do not change the folder" do
      assert_equal FOLDER_ID,
                   Drive::Client.folder_id_from("https://drive.google.com/drive/u/0/folders/#{FOLDER_ID}?usp=sharing")
    end

    test "an id pasted on its own is taken as it stands" do
      assert_equal FOLDER_ID, Drive::Client.folder_id_from(" #{FOLDER_ID} ")
    end

    # A file link resolved to an id would list nothing and read as an empty folder,
    # which hides the mistake instead of naming it.
    test "a link to something other than a folder is refused" do
      assert_nil Drive::Client.folder_id_from("https://drive.google.com/file/d/#{FOLDER_ID}/view")
      assert_nil Drive::Client.folder_id_from("https://example.com/#{FOLDER_ID}")
      assert_nil Drive::Client.folder_id_from("")
    end

    # Scope is the one chosen folder, and a deleted file is not part of it.
    test "the listing asks only for the chosen folder and skips the bin" do
      query = Drive::Client.list_query(FOLDER_ID)

      assert_includes query, "'#{FOLDER_ID}' in parents"
      assert_includes query, "trashed = false"
    end

    # A folder on a Shared Drive lists empty without these, which reads as an empty
    # folder rather than as the wrong kind of request.
    test "the listing reaches folders that live on a Shared Drive" do
      params = Drive::Client.list_params(FOLDER_ID, nil)

      assert params[:supportsAllDrives]
      assert params[:includeItemsFromAllDrives]
    end

    # One file Drive will not hand over is skipped; a grant it has stopped honouring
    # has to stop the run, so the two cannot share an exception.
    test "a refused grant and an unreadable file are different failures" do
      assert_kind_of Drive::Client::SignInFailure, Drive::Client.failure_for("401", "")
      assert_kind_of Drive::Client::FileFailure, Drive::Client.failure_for("404", "no such file")
      assert_kind_of Drive::Client::FileFailure, Drive::Client.failure_for("403", "cannotDownloadFile")
    end

    test "a listing comes back in name order so the review list holds still" do
      payload = { "files" => [ { "id" => "2", "name" => "Runbook.md", "mimeType" => "text/markdown" },
                               { "id" => "1", "name" => "Handbook", "mimeType" => Drive::File::DOCUMENT } ] }

      files = Drive::Client.parse_files(payload)

      assert_equal %w[Handbook Runbook.md], files.map(&:name)
      assert files.first.is_a?(Drive::File)
    end
  end
end
