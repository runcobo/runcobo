module HTTP
  class Request
    property route_params : Hash(String, String) = {} of String => String
  end
end

class HTTP::Server::Context
  # :nodoc:
  # The tracker of the server handling this request, so long-lived connections
  # can be closed on shutdown. Nil when a handler is called directly, as in specs.
  property runcobo_tracker : Runcobo::RequestTracker?
end
