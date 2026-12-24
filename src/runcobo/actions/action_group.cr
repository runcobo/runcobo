module Runcobo
  # Several actions in one class, each written as one call with a name:
  #
  # ```
  # class Posts < Blog::BaseAction
  #   before load_locale # for every action below
  #
  #   get "/posts/:id", :show_post do
  #     input = validate(ShowPostContract)
  #     post = store.get_post(id: input.id)
  #     render
  #   end
  #
  #   post "/posts", :create_post, before: authenticate, rate_limit: {to: 10, within: 1.minute} do
  #     # ...
  #   end
  # end
  # ```
  #
  # `:show_post` defines the action class `Posts::ShowPost`, a subclass of `Posts`, so
  # its contract is `Posts::ShowPostContract` and its template `posts/show_post`, as for
  # an action written as a class. `before`, `after` and `skip` take one method or an
  # array and apply to that action only; its `rate_limit` runs before its own filters.
  # A shared `before` runs ahead of an action's own `rate_limit`, which then doesn't
  # count the requests it refuses.
  #
  # Keep the group in `src/actions/posts.cr`, so `Posts` is defined before the contracts
  # and any action of the area that has a file of its own in `src/actions/posts/`.
  module ActionGroup
    {% for method in %w(get post put patch delete options head ws) %}
      macro {{method.id}}(url, name, *, before = nil, after = nil, skip = nil, rate_limit = nil, &block)
        \{% class_name = name.id.stringify.camelcase %}
        \{% if @type.has_constant?(class_name) %}
          \{% name.raise "#{@type} already has #{class_name.id}; give each action a different name" %}
        \{% end %}
        class \{{class_name.id}} < ::\{{@type}}
          {{method.id}} \{{url}}
          \{% if rate_limit %}
            rate_limit \{{rate_limit.double_splat}}
          \{% end %}
          \{% for kind, filters in {before: before, after: after, skip: skip} %}
            \{% for filter in (filters.is_a?(ArrayLiteral) ? filters : [filters]) %}
              \{% if filter %}
                \{{kind.id}} \{{filter.id}}
              \{% end %}
            \{% end %}
          \{% end %}

          call do
            \{{yield}}
          end

          # :nodoc:
          def self.openapi_source_lines : Range(Int32, Int32)?
            \{{block.line_number}}..\{{block.end_line_number}}
          end
        end
      end

      # A route without a name belongs to an action written as a class.
      # :nodoc:
      macro {{method.id}}(url, &block)
        \{% if @def %} # a helper of the action that has the same name
          self.{{method.id}}(\{{url}}) \{{block}}
        \{% else %}
          \{% message = "{{method.id}} #{url} in #{@type} needs a name for its action: {{method.id}} #{url}, :show_item do. An action written as a class needs call do instead" %}
          \{% url.raise message if block %}
          \{% ::Runcobo::Action::NAMELESS_ROUTES << {@type, url, message} %}
          self.route {{method.id.stringify.upcase}}, \{{url}}
        \{% end %}
      end
    {% end %}

    # :nodoc:
    macro route(method, url)
      {% unless @def %} # a helper of the action that has the same name
        {% ::Runcobo::Action::NAMELESS_ROUTES << {@type, url, "route #{method}, #{url} in #{@type} needs call do"} %}
      {% end %}
      self.route({{method}}, {{url}})
    end
  end
end
