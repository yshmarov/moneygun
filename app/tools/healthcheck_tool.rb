# frozen_string_literal: true

class HealthcheckTool < Avo::McpServer::Tool
  tool_name "healthcheck"
  capability "avo:read"

  description <<~DESC
    Run the production health checks (/healthcheck) and return each one's result: database, cache, jobs, mail, disk, deployed revision and the rest. Use it to answer "is everything working".
  DESC

  input_schema(properties: {})

  def self.perform(**)
    checks = Allgood::HealthcheckController.new.send(:run_checks)
    respond({ status: checks.all? { it[:success] } ? "ok" : "error", checks: })
  end
end
