require "http/server/handler"
require "uri"
require "../actions/live"

module Runcobo
  class RouteHandler
    include HTTP::Handler

    def call(context)
      # A WebSocket handshake is a GET, routed to the actions declared with `ws`.
      method = Runcobo::Live.upgrade_request?(context.request) ? "WS" : context.request.method
      url = "/#{method}#{context.request.path}"
      result = Runcobo::Action::TREE.find(url)
      if result.found?
        # Match on the raw path, then decode each value, so an encoded "/"
        # stays inside its parameter instead of changing which route matches.
        context.request.route_params = result.params.transform_values { |value| URI.decode(value) }
        {% if flag?(:runcobo_test) %}
          Runcobo::OpenAPI::Testing.dispatch(context, result.payload.name, method)
        {% end %}
        build_action(result.payload, context).call
      else
        {% if flag?(:runcobo_dev) %}
          return if Runcobo::OpenAPI::Docs.serve(context)
        {% end %}
        call_next(context)
      end
    end

    # Applications can attach typed dependencies before an action is called.
    protected def build_action(action_class : Runcobo::Action.class, context : HTTP::Server::Context) : Runcobo::Action
      action_class.new(context)
    end
  end
end
