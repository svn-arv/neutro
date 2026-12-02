require "test_helper"

module Actions
  class SeedGoldenCorpusTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    test "seeds every committed corpus file, with text extracted" do
      Actions::SeedGoldenCorpus.call(subdomain: "golden")

      account = Account.find_by!(subdomain: "golden")
      assert_predicate Actions::SeedGoldenCorpus.files, :any?, "the committed corpus must not be empty"
      assert_equal Actions::SeedGoldenCorpus.files.size, account.documents.count

      pdf = account.documents.find_by(source_filename: "billing-handbook.pdf")
      assert_match "Page 1", pdf.body, "a PDF must be stored as extracted text, not bytes"
    end

    test "the corpus account owns its documents" do
      Actions::SeedGoldenCorpus.call(subdomain: "golden")

      account = Account.find_by!(subdomain: "golden")
      assert_equal [ true ], account.documents.map { |d| d.uploaded_by.present? }.uniq
      assert_predicate account.memberships.find_by(user: account.documents.first.uploaded_by), :owner?
    end

    # A hit rate is only comparable across runs if re-seeding cannot drift the
    # corpus. Unchanged files must not bump a version or spend embedding tokens.
    test "re-seeding an unchanged corpus changes nothing and embeds nothing" do
      Actions::SeedGoldenCorpus.call(subdomain: "golden")
      account = Account.find_by!(subdomain: "golden")
      before = account.documents.count

      assert_no_enqueued_jobs(only: EmbedDocumentJob) do
        Actions::SeedGoldenCorpus.call(subdomain: "golden")
      end

      assert_equal before, account.reload.documents.count
      assert_equal [ 1 ], account.documents.pluck(:version).uniq
    end
  end
end
