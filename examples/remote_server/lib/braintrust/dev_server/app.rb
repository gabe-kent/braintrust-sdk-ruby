# frozen_string_literal: true

require "json"
require "rack"

module Braintrust
  module DevServer
    # Main Rack application for the dev server
    #
    # This is a thin Rack wrapper around the gem's handler classes.
    # Most of the logic is in Braintrust::Remote::Handlers.
    #
    class App
      def initialize(evaluators)
        @evaluators = evaluators
      end

      def call(env)
        request = Rack::Request.new(env)

        case [request.request_method, request.path]
        when ["GET", "/"]
          health_check
        when ["GET", "/list"]
          list_evaluators(env)
        when ["POST", "/eval"]
          run_eval(request, env)
        else
          not_found
        end
      rescue => e
        error_response(e)
      end

      private

      def health_check
        [200, {"Content-Type" => "text/plain"}, ["Hello, world!"]]
      end

      def list_evaluators(env)
        ctx = env["braintrust.context"]
        return json_error("Unauthorized", 401) unless ctx&.authorized?

        result = Braintrust::Remote::Handlers.list_evaluators(@evaluators)
        [200, {"Content-Type" => "application/json"}, [result.to_json]]
      end

      def run_eval(request, env)
        # Use gem's prepare_request helper for validation
        result = Braintrust::Remote::Handlers.prepare_request(
          context: env["braintrust.context"],
          body_json: request.body.read
        )

        # Return error if preparation failed
        unless result[:ok]
          return json_error(result[:error], result[:status])
        end

        # Route to appropriate handler
        if result[:stream]
          run_streaming_eval(env, result[:body])
        else
          run_sync_eval(env, result[:body])
        end
      end

      def run_sync_eval(env, body)
        ctx = env["braintrust.context"]

        result = Braintrust::Remote::Handlers.run_eval(
          evaluators: @evaluators,
          context: ctx,
          body: body
        )

        [result[:status], result[:headers], [result[:body].to_json]]
      end

      def run_streaming_eval(env, body)
        ctx = env["braintrust.context"]
        origin = env["HTTP_ORIGIN"] || "*"

        # Use Rack hijack for true streaming
        if env["rack.hijack"]
          run_hijack_streaming(env, ctx, body, origin)
        else
          run_buffered_streaming(ctx, body, origin)
        end
      end

      def run_hijack_streaming(env, ctx, body, origin)
        env["rack.hijack"].call
        io = env["rack.hijack_io"]

        # Write HTTP headers
        io.write(Braintrust::Remote::SSE.http_response_headers(origin))
        io.flush

        begin
          Braintrust::Remote::Handlers.run_eval_streaming(
            evaluators: @evaluators,
            context: ctx,
            body: body
          ) do |event_type, data|
            io.write(Braintrust::Remote::SSE.serialize_event(event_type, data))
            io.flush
          end
        rescue => e
          Braintrust::Log.error("[App] Streaming error: #{e.message}")
          io.write(Braintrust::Remote::SSE.serialize_event("error", {error: e.message}))
          io.flush
        ensure
          io.close
        end

        [-1, {}, []]
      end

      def run_buffered_streaming(ctx, body, origin)
        events = []

        Braintrust::Remote::Handlers.run_eval_streaming(
          evaluators: @evaluators,
          context: ctx,
          body: body
        ) do |event_type, data|
          events << Braintrust::Remote::SSE.serialize_event(event_type, data)
        end

        headers = Braintrust::Remote::SSE.headers_with_cors(origin)
        [200, headers, Braintrust::Remote::SSE::BufferedBody.new(events)]
      end

      def json_error(message, status)
        [status, {"Content-Type" => "application/json"}, [{error: message}.to_json]]
      end

      def not_found
        json_error("Not found", 404)
      end

      def error_response(error)
        Braintrust::Log.error("Error: #{error.message}")
        json_error("Internal error: #{error.message}", 500)
      end
    end
  end
end
