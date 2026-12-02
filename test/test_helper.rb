ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "turbo/broadcastable/test_helper"

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)

    fixtures :all

    # Broadcasting renders partial with no request; assertions test actual render.
    include Turbo::Broadcastable::TestHelper
    # Answering is a job; tests assert on finished exchange via perform_enqueued_jobs.
    include ActiveJob::TestHelper

    OmniAuth.config.test_mode = true

    # Replaces singleton method for the block (test-only seam; minitest 6 dropped built-in stub).
    # Providers read a chunk's document and section to label its source, so a test
    # that only cares about the text still hands them a record.
    def source_chunk(content, filename: "vouchers.md", section: "Vouchers")
      DocumentChunk.new(content: content, heading_path: section,
                        document: Document.new(source_filename: filename))
    end

    def stub_singleton(owner, name, replacement)
      original = owner.method(name)
      owner.singleton_class.send(:define_method, name, replacement)
      yield
    ensure
      owner.singleton_class.send(:define_method, name, original)
    end

    # Setting cached process-wide; value set in test outlives transaction rollback.
    def with_setting(name, value)
      Setting.public_send("#{name}=", value)
      yield
    ensure
      Setting.where(var: name.to_s).delete_all
      Setting.clear_cache
    end

    # Set environment variables for block duration; nil value unsets.
    def with_env(values)
      original = values.keys.index_with { |key| ENV[key] }
      values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
      yield
    ensure
      original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    end
  end
end

class ActionDispatch::IntegrationTest
  # Devise's sign_in / sign_out helpers for request/integration tests.
  include Devise::Test::IntegrationHelpers
end
