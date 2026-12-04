class HTTP::Server::Context
  property! blog_store : Blog::Store::Queries
end

module Blog
  # Puts the store on each request's context, where actions read it.
  class RouteHandler < Runcobo::RouteHandler
    def initialize(@store : Store::Queries)
    end

    protected def build_action(action_class : Runcobo::Action.class, context : HTTP::Server::Context) : Runcobo::Action
      context.blog_store = @store
      super
    end
  end
end
