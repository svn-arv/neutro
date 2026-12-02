require "test_helper"

class AskTest < ActionDispatch::IntegrationTest
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @member = User.create!(email: "member@neutro.test", password: "password123")
    Membership.create!(user: @member, account: @account, role: :member)

    @document = Actions::UploadDocument.call(account: @account, uploaded_by: @member,
                                             filename: "vouchers.md",
                                             content: "# Vouchers\n\nVoucher expiry is 30 days.")
    Actions::EmbedDocument.call(document: @document)

    sign_in @member
    host! "acme.example.com"
  end

  # Asking without conversation opens one; with one appends to it.
  # Draining queue before follow makes tests about finished answer, not queue.
  def ask(question, conversation: nil)
    perform_enqueued_jobs do
      post ask_path, params: { q: question, conversation_id: conversation&.id }.compact
    end
    follow_redirect!
    Conversation.owned_by(account: @account, user: @member).first
  end

  def ask_without_answering(question, conversation: nil)
    post ask_path, params: { q: question, conversation_id: conversation&.id }.compact
    follow_redirect!
    Conversation.owned_by(account: @account, user: @member).first
  end

  test "a confident question gets a cited answer linking its sources" do
    ask(@document.chunks.sole.content)

    assert_response :success
    assert_match "[1]", @response.body
    assert_match "Vouchers", @response.body
    assert_match document_path(@document), @response.body
  end

  test "an unanswerable question says so and lists the nearest documents" do
    ask("entirely unrelated gibberish query")

    assert_response :success
    assert_match "Not in the knowledge base", @response.body
    assert_match "Vouchers", @response.body, "nearest documents still linked"
  end

  # Two exhaustions: account cap (top-up clears) and daily cap (clears with day).
  test "the capped notice names no period the allowance actually keeps" do
    conversation = ask_without_answering("what expires?")
    answer = pending_answer(conversation)
    answer.update!(status: :capped)

    get conversation_path(conversation)

    notice = css_select("##{ActionView::RecordIdentifier.dom_id(answer)}").text
    assert_match "allowance is used up", notice
    assert_no_match(/month/i, notice)
  end

  # Restricting stops asking only; team keeps reading and searching.
  test "a restricted account cannot ask, and can still read and search" do
    @account.update!(status: :restricted)

    conversation = ask(@document.chunks.sole.content)

    answer = conversation.chat_messages.where(role: :answer).last
    assert_predicate answer, :restricted?
    notice = css_select("##{ActionView::RecordIdentifier.dom_id(answer)}").text
    assert_match(/asking is turned off/i, notice)
    assert_no_match(/allowance/i, notice, "a restriction does not reset with the day")

    get documents_path
    assert_response :success
    get search_path, params: { q: "voucher" }
    assert_response :success
  end

  # Internal note is for admin, not account.
  test "the restriction notice does not leak the internal note" do
    @account.update!(status: :restricted, note: "chargeback from acme, do not reinstate")

    conversation = ask(@document.chunks.sole.content)

    assert_no_match(/chargeback/i, @response.body)
    assert_no_match(/chargeback/i, conversation.chat_messages.where(role: :answer).last.content.to_s)
  end

  test "citations in the answer link to the evidence beside them" do
    ask(@document.chunks.sole.content)

    assert_select "a[href=?]", "#source-1", text: "[1]"
    assert_select "#source-1"
  end

  test "the thread keeps earlier exchanges instead of clearing on every ask" do
    conversation = ask("first question")
    ask(@document.chunks.sole.content, conversation: conversation)

    assert_response :success
    assert_match "first question", @response.body, "the earlier question is still on the page"
    assert_equal %w[question answer question answer],
                 ChatMessage.thread_for(conversation: conversation).map(&:role)
  end

  # Home page has no thread, sends no conversation id.
  test "a question asked from outside any conversation opens one and lands in it" do
    assert_difference -> { Conversation.count }, 1 do
      post ask_path, params: { q: "what expires?" }
    end

    conversation = Conversation.owned_by(account: @account, user: @member).sole
    assert_redirected_to conversation_path(conversation)
    assert_equal "what expires?", conversation.title, "titled by the question that opened it"
  end

  test "asking inside a conversation appends rather than starting another" do
    conversation = ask("first question")

    assert_no_difference -> { Conversation.count } do
      ask("second question", conversation: conversation)
    end
  end

  test "an answer keeps the sources it was given, even after re-embedding" do
    conversation = ask(@document.chunks.sole.content)
    Actions::EmbedDocument.call(document: @document)

    answer = ChatMessage.thread_for(conversation: conversation).find_by(role: :answer)
    assert answer.sources.any?
    assert_equal "Vouchers", answer.sources.first["title"]
  end

  test "deleting a conversation takes only that one" do
    kept = ask("keep this")
    doomed = ask("delete this")

    delete conversation_path(doomed)

    assert_redirected_to ask_path
    assert_equal [ kept ], Conversation.owned_by(account: @account, user: @member).to_a
    assert_empty ChatMessage.thread_for(conversation: doomed)
  end

  # /ask/:id is a surface the thread never had before: it used to be reachable
  # only as "mine", never by id. Both halves of the scope have to hold.
  test "another organization's conversation is not found" do
    stranger = User.create!(email: "stranger@neutro.test", password: "password123")
    elsewhere = Account.create!(name: "Globex", subdomain: "globex")
    Membership.create!(user: stranger, account: elsewhere, role: :member)
    theirs = Conversation.open(account: elsewhere, user: stranger, question: "their question")

    get conversation_path(theirs)

    assert_response :not_found
  end

  test "a teammate's conversation is not found, even inside my own organization" do
    mine = ask("my private question")

    other = User.create!(email: "other@neutro.test", password: "password123")
    Membership.create!(user: other, account: @account, role: :member)
    sign_in other
    get conversation_path(mine)

    assert_response :not_found
  end

  test "a teammate's conversations are not listed beside mine" do
    ask("my private question")

    other = User.create!(email: "other@neutro.test", password: "password123")
    Membership.create!(user: other, account: @account, role: :member)
    sign_in other
    get ask_path

    assert_response :success
    assert_no_match "my private question", @response.body
  end

  test "the sidebar lists my conversations, most recently used first" do
    ask("oldest question")
    ask("newest question")

    get ask_path

    assert_equal [ "newest question", "oldest question" ],
                 css_select("[data-conversation-list] a").map { |link| link.text.strip }
  end

  test "the answer renders as formatted markdown, not raw syntax" do
    ask(@document.chunks.sole.content)

    assert_response :success
    assert_no_match(/\*\*/, @response.body, "no unrendered markdown emphasis")
  end

  test "a blank question renders the ask page" do
    get ask_path

    assert_response :success
    assert_match "Ask", @response.body
  end

  # Recording question up front: survives switching threads without aborting.
  test "a question still being answered is on the page after switching away and back" do
    conversation = ask_without_answering("what expires?")
    other = ask_without_answering("somewhere else")

    get conversation_path(other)
    get conversation_path(conversation)

    assert_response :success
    assert_match "what expires?", @response.body
    assert_select "##{ActionView::RecordIdentifier.dom_id(pending_answer(conversation))} [role=status]",
                  1, "the bubble standing in for the answer"
  end

  test "a question still being answered survives a plain reload" do
    conversation = ask_without_answering("what expires?")

    get conversation_path(conversation)

    assert_match "what expires?", @response.body
    assert_predicate pending_answer(conversation), :pending?
  end

  test "the composer offers a stop control only while an answer is pending" do
    conversation = ask_without_answering("what expires?")

    get conversation_path(conversation)
    assert_select "form[action=?]", stop_conversation_path(conversation)
    assert_select "input[name=q][disabled]", 1, "asking again while one is running"

    perform_enqueued_jobs
    get conversation_path(conversation)
    assert_select "form[action=?]", stop_conversation_path(conversation), false
  end

  # Stopping is server decision; dropping browser request would leave job running.
  test "stopping keeps the question and records no answer" do
    conversation = ask_without_answering("what expires?")

    post stop_conversation_path(conversation)
    perform_enqueued_jobs

    assert_predicate pending_answer(conversation, any_status: true), :stopped?
    assert_match "what expires?", ChatMessage.thread_for(conversation: conversation).first.content
    assert_nil pending_answer(conversation, any_status: true).content
  end

  test "a second question while one is still running is refused rather than queued" do
    conversation = ask_without_answering("what expires?")

    assert_no_difference -> { ChatMessage.count } do
      post ask_path, params: { q: "and codes?", conversation_id: conversation.id }
    end

    assert_redirected_to conversation_path(conversation)
  end

  def pending_answer(conversation, any_status: false)
    scope = conversation.chat_messages.where(role: :answer)
    (any_status ? scope : scope.where(status: :pending)).last
  end

  test "the composer inside a conversation carries its id" do
    conversation = ask("first question")

    get conversation_path(conversation)

    assert_select "form input[name=conversation_id][value=?]", conversation.id.to_s
  end

  # Model is per conversation, free to switch; dropdown in composer not settings.
  test "the composer offers every measured model, with the current one chosen" do
    conversation = ask("first question")

    get conversation_path(conversation)

    AI::GenerationModels.ids.each do |id|
      assert_select "select[name=generation_model] option[value=?]", id
    end
  end

  test "asking with a model records it on the conversation" do
    chosen = AI::GenerationModels.ids.first

    perform_enqueued_jobs do
      post ask_path, params: { q: "what expires?", generation_model: chosen }
    end

    assert_equal chosen, Conversation.owned_by(account: @account, user: @member).first.generation_model
  end

  # Switching applies from next question on; earlier answers stay as written.
  test "switching mid-conversation changes what answers the next question" do
    conversation = ask("first question")
    chosen = AI::GenerationModels.ids.first

    perform_enqueued_jobs do
      post ask_path, params: { q: "and after that?", conversation_id: conversation.id,
                               generation_model: chosen }
    end

    assert_equal chosen, conversation.reload.generation_model
  end

  test "a model the organization named is offered beside the measured ones" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture",
                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })
    conversation = ask("first question")

    get conversation_path(conversation)

    assert_select "select[name=generation_model] option[value=?]", "anthropic/claude-sonnet-4"
  end

  test "asking on a model the organization named records it on the conversation" do
    @account.update!(ai_api_key: "account-provisioned-key-fixture",
                     ai_config: { "generation_models" => [ "anthropic/claude-sonnet-4" ] })
    conversation = ask("first question")

    perform_enqueued_jobs do
      post ask_path, params: { q: "and after that?", conversation_id: conversation.id,
                               generation_model: "anthropic/claude-sonnet-4" }
    end

    assert_equal "anthropic/claude-sonnet-4", conversation.reload.generation_model
  end

  # Select only offers models org may use; tampered form ignored, uses existing model.
  test "a model nobody measured is ignored rather than asked of" do
    conversation = ask("first question")

    perform_enqueued_jobs do
      post ask_path, params: { q: "and after that?", conversation_id: conversation.id,
                               generation_model: "openai/gpt-oss-20b:free" }
    end

    assert_nil conversation.reload.generation_model
    assert_equal 4, conversation.chat_messages.count, "the question was still answered"
  end

  # Unhelpful confident answer is the gap log's one invisible failure.
  test "an answer marked unhelpful joins the backlog its own query said was fine" do
    conversation = ask(@document.chunks.sole.content)
    answer = conversation.chat_messages.where(role: :answer).sole
    assert answer.answered?
    assert_empty @account.queries.gaps.to_a

    post rate_answer_path(answer), params: { rating: "unhelpful" }

    gap = @account.queries.gaps.sole
    assert_equal 1, gap.times_asked
    assert_equal :marked_unhelpful, gap.shortfall
  end

  test "an answer can be marked helpful, and stays out of the backlog" do
    conversation = ask(@document.chunks.sole.content)
    answer = conversation.chat_messages.where(role: :answer).sole

    post rate_answer_path(answer), params: { rating: "helpful" }

    assert_redirected_to conversation_path(conversation)
    assert_empty @account.queries.gaps.to_a
    assert answer.query.helpful
  end

  # Conversation is one person's inside org; reaching another's answer by id misses.
  test "a teammate cannot rate an answer in someone else's thread" do
    conversation = ask(@document.chunks.sole.content)
    answer = conversation.chat_messages.where(role: :answer).sole
    teammate = User.create!(email: "teammate@neutro.test", password: "password123")
    Membership.create!(user: teammate, account: @account, role: :member)
    sign_in teammate

    post rate_answer_path(answer), params: { rating: "unhelpful" }

    assert_response :not_found
    assert_nil answer.reload.query&.helpful
  end

  test "only an answered message offers the buttons" do
    conversation = ask("entirely unrelated gibberish query")
    declined = conversation.chat_messages.where(role: :answer).sole
    assert declined.declined?

    get conversation_path(conversation)

    assert_select "form[action=?]", rate_answer_path(declined), count: 0
  end

  # Age shown so reader can distinguish recent from old documents.
  test "the evidence pane says how long ago the cited document's text changed" do
    @document.update!(content_updated_at: 4.months.ago)
    conversation = ask(@document.chunks.sole.content)

    get conversation_path(conversation)

    assert_response :success
    assert_match "4 months ago", @response.body
  end

  # Deleted document: sources snapshot title/excerpt, never a timestamp.
  test "a deleted document's citation carries no age" do
    conversation = ask(@document.chunks.sole.content)
    @document.destroy!

    get conversation_path(conversation)

    assert_response :success
    assert_match "Vouchers", @response.body
    assert_no_match(/Updated .* ago/, @response.body)
  end

  # Source snapshot outlives document; deleted one still reads but link 404s.
  test "the evidence pane drops the link when the cited document is gone" do
    ask(@document.chunks.sole.content)
    path = document_path(@document)
    conversation = Conversation.owned_by(account: @account, user: @member).first
    @document.destroy!

    get conversation_path(conversation)

    assert_response :success
    assert_match "Vouchers", @response.body
    assert_no_match(/#{Regexp.escape(path)}/, @response.body)
  end

  test "a capped answer names a deleted document without linking it" do
    conversation = ask(@document.chunks.sole.content)
    conversation.chat_messages.where(role: :answer).last.update!(status: :capped)
    path = document_path(@document)
    @document.destroy!

    get conversation_path(conversation)

    assert_response :success
    assert_match "Vouchers", @response.body
    assert_no_match(/#{Regexp.escape(path)}/, @response.body)
  end
end
