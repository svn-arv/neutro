require "test_helper"

module Actions
  class ImportArchiveTest < ActiveSupport::TestCase
    setup do
      @account = Account.create!(name: "Acme", subdomain: "acme")
      @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
    end

    def zip_io(entries)
      Zip::OutputStream.write_buffer do |zos|
        entries.each do |name, content|
          zos.put_next_entry(name)
          zos.write(content)
        end
      end.tap(&:rewind)
    end

    test "imports markdown entries and skips everything else" do
      io = zip_io(
        "a.md" => "# Alpha",
        "docs/b.md" => "Beta body",
        "notes.txt" => "not markdown",
        "__MACOSX/._a.md" => "resource fork junk",
        ".hidden.md" => "hidden"
      )

      docs = Actions::ImportArchive.call(account: @account, uploaded_by: @uploader, io: io)

      assert_equal 2, docs.size
      assert_equal %w[a.md docs/b.md], @account.documents.order(:source_filename).pluck(:source_filename)
    end

    test "re-importing the same archive is a no-op" do
      2.times { Actions::ImportArchive.call(account: @account, uploaded_by: @uploader, io: zip_io("a.md" => "# Alpha")) }

      assert_equal 1, @account.documents.count
      assert_equal 1, @account.documents.sole.version
    end
  end
end
