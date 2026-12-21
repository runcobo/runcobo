require "spec"
# Before Runcobo loads, as in the spec_helper that `cobo init` writes.
ENV["RUNCOBO_ENV"] ||= "test"
require "../src/runcobo.cr"

ENV["SKIP_LOG"] = "true"

# zh-TW only translates some keys and falls back to zh-CN for the rest.
Runcobo.i18n(default: :en, available: [:en, :"zh-CN", :"zh-TW"], path: "spec/fixtures/i18n/runtime",
  fallbacks: {"zh-TW": "zh-CN"})

def run_server
  server = Runcobo::Server.new
  server.port = 3222
  client = server.client

  around_all do |example|
    spawn { server.listen }
    sleep 0.5
    example.run
  ensure
    server.close
  end

  before_each { client.close }

  client
end
