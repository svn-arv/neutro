require "test_helper"

class DocumentTest < ActiveSupport::TestCase
  setup do
    @account = Account.create!(name: "Acme", subdomain: "acme")
    @uploader = User.create!(email: "uploader@neutro.test", password: "password123")
  end

  def build_document(overrides = {})
    Document.new({ account: @account, uploaded_by: @uploader, title: "T", body: "b",
                   source_filename: "t.md", checksum: "abc" }.merge(overrides))
  end

  test "valid with account, uploader, title, body, filename, and checksum" do
    assert build_document.valid?
  end

  test "requires title, body, source_filename, and checksum" do
    %i[title body source_filename checksum].each do |attr|
      assert_not build_document(attr => nil).valid?, "#{attr} should be required"
    end
  end

  test "filename is unique per account, not globally" do
    build_document.save!
    other_account = Account.create!(name: "Beta", subdomain: "beta")

    assert build_document(account: other_account).valid?
    assert_not build_document(title: "Other", checksum: "zzz").valid?
  end

  test "starts pending at version 1" do
    doc = build_document.tap(&:save!)
    assert doc.pending?
    assert_equal 1, doc.version
  end
end
