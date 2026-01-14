# frozen_string_literal: true

module Braintrust
  module DevServer
    module Middleware
      # Authorization middleware that validates requests and creates Braintrust context
      #
      # This middleware uses the gem's RequestContext class for authentication.
      #
      class Authorization
        PROTECTED_PATHS = %w[/list /eval].freeze

        def initialize(app, allowed_org_name: nil)
          @app = app
          @allowed_org_name = allowed_org_name
        end

        def call(env)
          request = Rack::Request.new(env)

          # Only check auth for protected paths
          if PROTECTED_PATHS.include?(request.path)
            result = authorize(env)
            return result if result # Error response
          end

          @app.call(env)
        end

        private

        def authorize(env)
          # Use gem's RequestContext to create authenticated context
          ctx = Braintrust::Remote::RequestContext.from_headers(env)

          # Check org restriction
          if @allowed_org_name && @allowed_org_name != ctx.org_name
            return json_error(
              "Org '#{ctx.org_name}' is not allowed. Only org '#{@allowed_org_name}' is allowed.",
              403
            )
          end

          Braintrust::Log.debug("[AUTH] Authorized: org=#{ctx.org_name}, api_url=#{ctx.state.api_url}")

          # Store context in env for handlers
          env["braintrust.context"] = ctx

          nil # Success, continue to app
        rescue ArgumentError => e
          # Missing required headers
          Braintrust::Log.warn("[AUTH] Missing headers: #{e.message}")
          json_error(e.message, 400)
        rescue Braintrust::Error => e
          # Login failed
          Braintrust::Log.warn("[AUTH] Login failed: #{e.message}")
          json_error("Unauthorized - #{e.message}", 401)
        rescue => e
          Braintrust::Log.error("[AUTH] Error: #{e.message}")
          json_error("Authorization error", 500)
        end

        def json_error(message, status)
          [
            status,
            {"Content-Type" => "application/json"},
            [{error: message}.to_json]
          ]
        end
      end
    end
  end
end
