# frozen_string_literal: true

module Braintrust
  module DevServer
    module Middleware
      # CORS middleware for handling cross-origin requests from Braintrust playground
      #
      # This middleware demonstrates using the gem's ServerHelpers::CORS for:
      # - Origin validation
      # - Standard CORS headers
      #
      class Cors
        def initialize(app)
          @app = app
        end

        def call(env)
          request = Rack::Request.new(env)
          origin = request.get_header("HTTP_ORIGIN")

          # Handle preflight requests
          if request.request_method == "OPTIONS"
            return preflight_response(origin, request)
          end

          # Process the request
          status, headers, body = @app.call(env)

          # Add CORS headers to response using gem's ServerHelpers
          cors_headers = Braintrust::Remote::ServerHelpers::CORS.headers_for_origin(origin)
          headers.merge!(cors_headers)

          [status, headers, body]
        end

        private

        def preflight_response(origin, request)
          # Check if this is a Private Network Access preflight
          pna_requested = request.get_header("HTTP_ACCESS_CONTROL_REQUEST_PRIVATE_NETWORK")

          # Use gem's ServerHelpers to get CORS headers
          headers = Braintrust::Remote::ServerHelpers::CORS.headers_for_origin(
            origin,
            include_private_network: pna_requested
          )

          # Match Python: return 200 OK for preflight
          [200, headers, [""]]
        end
      end
    end
  end
end
