require "test_helper"

class PdfExtractorTest < ActiveSupport::TestCase
  def fixture
    File.open(file_fixture("billing-handbook.pdf"))
  end

  test "pulls the text off every page, not just the first" do
    markdown = PdfExtractor.call(fixture, filename: "billing-handbook.pdf")

    assert_match "Refunds take 5 working days", markdown
    assert_match "A failed payment retries after 1, 3, and 7 days", markdown
  end

  # Pages as headings keep citations reading "Doc › Page 2" through the heading-aware chunker.
  test "each page becomes a heading the chunker can path" do
    markdown = PdfExtractor.call(fixture, filename: "billing-handbook.pdf")

    assert_match(/^## Page 1$/, markdown)
    assert_match(/^## Page 2$/, markdown)

    paths = Chunker.chunk(markdown).map(&:heading_path)
    assert_includes paths, "Billing handbook › Page 1"
    assert_includes paths, "Billing handbook › Page 2"
  end

  test "the document title comes from PDF metadata, falling back to the filename" do
    assert_match(/^# Billing handbook$/, PdfExtractor.call(fixture, filename: "whatever.pdf"))
    assert_match(/^# quarterly-report$/, PdfExtractor.compose(title: nil, pages: [ "x" ], filename: "quarterly-report.pdf"))
  end

  # Prose in a PDF can start with a #. Left alone it would forge a heading and
  # rewrite the citation path of everything after it.
  test "text that looks like a heading cannot forge one" do
    markdown = PdfExtractor.compose(title: "Doc", pages: [ "# Not a heading\nplain line" ], filename: "d.pdf")

    assert_no_match(/^# Not a heading$/, markdown)
    assert_match "Not a heading", markdown
    assert_equal [ "Doc › Page 1" ], Chunker.chunk(markdown).map(&:heading_path).uniq
  end

  test "a file that is not a PDF raises rather than reaching the pipeline" do
    assert_raises(PdfExtractor::Unreadable) do
      PdfExtractor.call(StringIO.new("this is not a pdf"), filename: "fake.pdf")
    end
  end

  test "a PDF with no text layer raises, since embedding nothing is worse than failing" do
    empty = Rails.root.join("tmp/no-text-layer.pdf")
    empty.binwrite(file_fixture("billing-handbook.pdf").binread.sub("Refunds take 5 working days to reach the customer's bank.", "").sub("A failed payment retries after 1, 3, and 7 days.", ""))

    assert_raises(PdfExtractor::Unreadable) { PdfExtractor.call(File.open(empty), filename: "scan.pdf") }
  ensure
    FileUtils.rm_f(empty)
  end
end
