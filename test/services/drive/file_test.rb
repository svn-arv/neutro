require "test_helper"

module Drive
  class FileTest < ActiveSupport::TestCase
    DOC = "application/vnd.google-apps.document".freeze
    SHEET = "application/vnd.google-apps.spreadsheet".freeze
    FOLDER = "application/vnd.google-apps.folder".freeze

    def drive_file(attributes)
      Drive::File.new({ "id" => "1abc" }.merge(attributes))
    end

    # A Doc carries no extension in Drive, and DocumentText only reads .md and .pdf.
    test "a Google Doc is exported as markdown so DocumentText will read it" do
      file = drive_file("name" => "Onboarding", "mimeType" => DOC)

      assert file.importable?
      assert_equal "text/markdown", file.export_mime_type
      assert_equal "drive/1abc/Onboarding.md", file.source_filename
    end

    test "a markdown file is downloaded as it stands rather than exported" do
      file = drive_file("name" => "runbook.md", "mimeType" => "text/markdown")

      assert file.importable?
      assert_nil file.export_mime_type
      assert_equal "drive/1abc/runbook.md", file.source_filename
    end

    test "a PDF keeps its extension so PdfExtractor takes it" do
      file = drive_file("name" => "policy.pdf", "mimeType" => "application/pdf")

      assert file.importable?
      assert_nil file.export_mime_type
      assert_equal "drive/1abc/policy.pdf", file.source_filename
    end

    # The review list has to name what it is leaving behind, not omit it silently.
    test "a spreadsheet is named in the listing but is not importable" do
      file = drive_file("name" => "Budget", "mimeType" => SHEET)

      assert_not file.importable?
      assert_equal "Spreadsheet", file.kind
    end

    test "an unrecognised type is still labelled rather than shown as a mime type" do
      file = drive_file("name" => "logo.png", "mimeType" => "image/png")

      assert_not file.importable?
      assert_equal "Other", file.kind
    end

    # Scope is the one folder that was chosen; a nested folder is not a document.
    test "a folder is not importable" do
      file = drive_file("name" => "Archive", "mimeType" => FOLDER)

      assert_not file.importable?
      assert_equal "Folder", file.kind
    end

    # UploadDocument upserts on source_filename, so a shared name would overwrite.
    test "two files sharing a name get separate filenames" do
      first = Drive::File.new("id" => "1abc", "name" => "README.md", "mimeType" => "text/markdown")
      second = Drive::File.new("id" => "2def", "name" => "README.md", "mimeType" => "text/markdown")

      assert_not_equal first.source_filename, second.source_filename
    end
  end
end
