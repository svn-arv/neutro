require "test_helper"

class AnswerHtmlTest < ActiveSupport::TestCase
  test "markdown becomes real formatting instead of visible syntax" do
    html = AnswerHtml.call("Two rules:\n\n- **Refunds** take 5 days\n- Prepay is `non-refundable`")

    assert_match "<strong>Refunds</strong>", html
    assert_match "<li>", html
    assert_match "<code>non-refundable</code>", html
    assert_no_match(/\*\*/, html)
  end

  test "tables survive, since models reach for them when comparing plans" do
    html = AnswerHtml.call("| Plan | Price |\n| --- | --- |\n| Team | 22 |")

    assert_match "<table", html
    assert_match "<td>Team</td>", html
  end

  # Answer is model output from uploaded docs; injection surface twice over.
  test "script and event handlers are stripped" do
    html = AnswerHtml.call("Hi <script>alert(1)</script> and <img src=x onerror=alert(2)>")

    assert_no_match(/<script/i, html)
    assert_no_match(/onerror/i, html)
    assert_match "Hi", html
  end

  test "citations become links to the evidence beside the answer" do
    html = AnswerHtml.call("Vouchers expire in 30 days [1], and never stack [2].")

    assert_match %(href="#source-1"), html
    assert_match %(href="#source-2"), html
  end

  # Models combine citations. Gemini answered "[1, 2]" on the second question of
  # a live thread, and a linker that only knows "[1]" leaves those dead.
  test "a combined citation links each source it names" do
    html = AnswerHtml.call("Refunds take 5 working days [1, 2].")

    assert_match %(href="#source-1"), html
    assert_match %(href="#source-2"), html
    assert_match "[", html, "the brackets survive"
  end

  test "citation lists written without spaces or with ranges still link" do
    assert_match %(href="#source-3"), AnswerHtml.call("See [2,3].")
    assert_match %(href="#source-4"), AnswerHtml.call("See [4-5].")
  end

  # Model sometimes returns full-width brackets; intermittent variants silently
  # detach evidence. This pane exists to catch that.
  test "a full-width bracket citation links like an ASCII one" do
    html = AnswerHtml.call("Vouchers expire in 30 days 【1】.")

    assert_match %(href="#source-1"), html
    assert_match "【1】", html, "the brackets survive as the model wrote them"
  end

  # Half a pair is the model losing its place mid-token, not a citation.
  test "a mismatched bracket pair is not a citation" do
    assert_no_match "href=", AnswerHtml.call("Vouchers expire [1】.")
  end

  # Only newest answer owns evidence pane; older citations would link wrong sources.
  test "an older answer keeps its citation numbers but not its links" do
    html = AnswerHtml.call("Vouchers expire in 30 days [1].", linked: false)

    assert_no_match "href=", html
    assert_match "[1]", html
  end

  test "a citation inside code is left alone" do
    html = AnswerHtml.call("Use the array `items[1]` for that.")

    assert_no_match %(href="#source-1"), html
  end

  test "the rendered answer is marked safe for the view" do
    assert_predicate AnswerHtml.call("hello"), :html_safe?
  end
end
