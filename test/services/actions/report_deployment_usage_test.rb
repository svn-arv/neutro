require "test_helper"

module Actions
  class ReportDeploymentUsageTest < ActiveSupport::TestCase
    def account(subdomain, own_key: nil)
      Account.create!(name: subdomain.titleize, subdomain: subdomain, ai_api_key: own_key)
    end

    def draw(account, times)
      Actions::RecordUsage.call(account: account, questions: times)
    end

    test "a row per account carries today's questions and this month's tokens" do
      acme = account("acme")
      draw(acme, 4)
      Actions::RecordUsage.call(account: acme, embedding_tokens: 900, generation_tokens: 120)

      row = Actions::ReportDeploymentUsage.call.rows.sole

      assert_equal "acme", row.subdomain
      assert_equal 4, row.questions_today
      assert_equal 900, row.embedding_tokens
      assert_equal 120, row.generation_tokens
    end

    test "accounts are ordered by today's questions, largest first" do
      quiet = account("quiet")
      loud = account("loud")
      middling = account("middling")
      draw(loud, 9)
      draw(middling, 3)

      assert_equal %w[loud middling quiet], Actions::ReportDeploymentUsage.call.rows.map(&:subdomain)
    end

    # Provisioning is not wired into signup yet, so some accounts still answer on the
    # deployment's key. This total is what is left to provision, and it should reach zero.
    test "an account on its own key is marked and left out of the deployment-key total" do
      shared = account("shared")
      independent = account("independent", own_key: "sk-its-own")
      draw(shared, 2)
      draw(independent, 30)

      report = Actions::ReportDeploymentUsage.call

      assert_equal 2, report.shared_key_questions_today
      assert report.rows.find { |row| row.subdomain == "independent" }.own_key
      assert_not report.rows.find { |row| row.subdomain == "shared" }.own_key
    end

    # Restrictions are set from console and invisible elsewhere; visible only here.
    test "a restricted account is named with the reason it was restricted" do
      restricted = account("restricted")
      restricted.update!(status: :restricted, note: "chargeback, do not reinstate")

      row = Actions::ReportDeploymentUsage.call.rows.sole

      assert_equal "restricted", row.status
      assert_equal "chargeback, do not reinstate", row.note
    end

    test "yesterday's questions are not today's" do
      acme = account("acme")
      AccountMeter.create!(account: acme, metric: "questions", period: "day",
                           period_start: Date.yesterday, value: 40)

      assert_equal 0, Actions::ReportDeploymentUsage.call.rows.sole.questions_today
    end
  end
end
