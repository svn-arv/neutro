require "test_helper"

class DocumentTextTest < ActiveSupport::TestCase
  test "markdown passes through unchanged" do
    assert_equal "# Hi\n\nthere", DocumentText.call(filename: "a.md", io: StringIO.new("# Hi\n\nthere"))
  end

  test "a PDF arrives as markdown with page headings" do
    text = DocumentText.call(filename: "b.pdf", io: File.open(file_fixture("billing-handbook.pdf")))

    assert_match(/^## Page 1$/, text)
  end

  # Uploading a .md that is really binary used to raise deep in the pipeline and
  # surface as a 500. It is a refusal, not a crash.
  test "a markdown file that is not valid UTF-8 is refused" do
    assert_raises(DocumentText::Unsupported) do
      DocumentText.call(filename: "a.md", io: StringIO.new("\xff\xfe\x00binary"))
    end
  end

  test "an unknown extension is refused" do
    assert_raises(DocumentText::Unsupported) { DocumentText.call(filename: "a.png", io: StringIO.new("x")) }
  end

  test "zip imports ask what is worth reading before reading it" do
    assert DocumentText.supported?("notes.md")
    assert DocumentText.supported?("handbook.PDF"), "extension matching is case-insensitive"
    assert_not DocumentText.supported?("logo.png")
  end
end
