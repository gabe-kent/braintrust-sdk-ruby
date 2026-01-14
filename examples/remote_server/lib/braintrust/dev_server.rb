# frozen_string_literal: true

require_relative "dev_server/app"
require_relative "dev_server/middleware/authorization"
require_relative "dev_server/middleware/cors"
require_relative "dev_server/sse"

module Braintrust
  module DevServer
    class << self
      # Start the dev server
      # @param evaluators [Hash<String, Evaluator>] Evaluators to expose (name -> evaluator)
      # @param host [String] Host to bind to
      # @param port [Integer] Port to bind to
      # @param org_name [String, nil] Restrict access to specific org
      def run(evaluators:, host: "127.0.0.1", port: 8300, org_name: nil)
        Braintrust::Log.info("Starting dev server on http://#{host}:#{port}")
        Braintrust::Log.info("Loaded #{evaluators.length} evaluator(s): #{evaluators.keys}")

        app = build_app(evaluators, org_name: org_name)
        run_puma(app, host, port)
      end

      private

      def run_puma(app, host, port)
        require "puma"
        require "puma/configuration"
        require "puma/launcher"

        Braintrust::Log.info("Puma: High-performance concurrent server")

        config = Puma::Configuration.new do |user_config|
          user_config.bind "tcp://#{host}:#{port}"
          user_config.app app
          user_config.workers 0
          user_config.threads 1, 5
          user_config.environment "development"
          user_config.first_data_timeout(-1)
        end

        launcher = Puma::Launcher.new(config)
        launcher.run
      end

      public

      # Build the Rack app (useful for testing or mounting in Rails)
      # @param evaluators [Hash<String, Evaluator>] Evaluators to expose
      # @param org_name [String, nil] Restrict access to specific org
      # @return [Rack::Builder] The Rack application
      def build_app(evaluators, org_name: nil)
        Rack::Builder.new do
          use Braintrust::DevServer::Middleware::Cors
          use Braintrust::DevServer::Middleware::Authorization, allowed_org_name: org_name

          run Braintrust::DevServer::App.new(evaluators)
        end
      end
    end
  end
end
