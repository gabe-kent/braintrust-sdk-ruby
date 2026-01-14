# frozen_string_literal: true

# This file is now mostly a re-export of gem classes for convenience.
# The actual SSE implementation is in Braintrust::Remote::SSE.

module Braintrust
  module DevServer
    # SSE helpers - delegates to Braintrust::Remote::SSE
    #
    # This is kept for backwards compatibility with existing code.
    # New code should use Braintrust::Remote::SSE directly.
    #
    module SSE
      HEADERS = Braintrust::Remote::SSE::HEADERS

      def self.serialize_sse_event(event_type, data)
        Braintrust::Remote::SSE.serialize_event(event_type, data)
      end

      # Re-export streaming body classes
      QueueStream = Braintrust::Remote::SSE::QueueStream
      QueueBody = Braintrust::Remote::SSE::QueueBody
      BufferedStream = Braintrust::Remote::SSE::BufferedStream
      BufferedBody = Braintrust::Remote::SSE::BufferedBody

      # Alias for backwards compatibility
      StreamingQueueBody = QueueBody
      StreamingBody = BufferedBody
    end
  end
end
