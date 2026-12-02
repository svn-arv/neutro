require "test_helper"

class DocumentChunkTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
    @document = Document.create!(account: @account, uploaded_by: @uploader, title: "Vouchers",
                                 body: "b", source_filename: "v.md", checksum: "c1")
    @provider = AI::FakeProvider.new
  end

  def create_chunk(account:, document:, text:, position: 0)
    DocumentChunk.create!(
      account: account, document: document, position: position, content: text,
      heading_path: "Vouchers", token_count: 10, document_version: document.version,
      embedding: @provider.embed([ text ]).vectors.first
    )
  end

  test "valid with content, position, and a 1024-dim embedding" do
    chunk = create_chunk(account: @account, document: @document, text: "voucher expiry is 30 days")
    assert chunk.persisted?
    assert_equal 1024, chunk.embedding.size
  end

  test "vector search scoped to an account never returns another tenant's chunks" do
    mine = create_chunk(account: @account, document: @document, text: "voucher expiry is 30 days")

    other_account = Account.create!(name: "Beta", subdomain: "beta")
    other_doc = Document.create!(account: other_account, uploaded_by: @uploader, title: "Same",
                                 body: "b", source_filename: "v.md", checksum: "c1")
    # Identical text embeds identically — the closest possible cross-tenant decoy.
    create_chunk(account: other_account, document: other_doc, text: "voucher expiry is 30 days")

    query_vector = @provider.embed([ "voucher expiry is 30 days" ]).vectors.first
    results = DocumentChunk.where(account: @account).nearest_neighbors(:embedding, query_vector, distance: "cosine").first(5)

    assert_equal [ mine.id ], results.map(&:id), "cross-tenant chunk leaked into vector search"
  end
end
