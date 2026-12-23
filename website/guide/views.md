---
description: Write JSON with Jbuilder and HTML with Water or ECR, in templates compiled into your app.
---

# Views

A template turns an action's result into JSON or HTML. `render` finds the one named after the action:

```crystal [src/actions/posts.cr]
get "/posts/:id", :show_post do
  input = validate(ShowPostContract)
  if post = store.get_post?(id: input.id)
    render   # src/views/posts/show_post.jbuilder
  else
    not_found "post"
  end
end
```

```crystal [src/views/posts/show_post.jbuilder]
json.id post.id
json.title post.title
```

A template can use the local variables of the block that renders it, such as `post`, and the action's methods. It's compiled into your app, so a missing file or a misspelled field stops the build, and you don't deploy template files.

There are three kinds, chosen by file extension:

| | Writes | Looks like |
| --- | --- | --- |
| [Jbuilder](#jbuilder), the default | JSON | Rails' Jbuilder |
| [Water](#water) | HTML | Crystal, with tags as methods |
| [ECR](#ecr) | HTML or any text | ERB: `<%= %>` tags in a file |

## Choose what to render

```crystal
render status_code: 201
render :summary                                  # posts/summary, in the same area
render "posts/partials/post"                     # a path from src/views
render engine: :water, layout: "application"     # HTML, inside a layout
render layout: nil                               # without the usual layout
```

Jbuilder responses are `application/json`, the others `text/html`. `dir:` and `layout_dir:` look in another folder for one call.

## Jbuilder

```crystal [src/views/posts/list_posts.jbuilder]
json.array!("posts", posts) do |json, post|
  json.id post.id
  json.title post.title
end
json.meta do |json|
  json.page pagination.page
  json.total total
end
```

```json
{"posts": [{"id": 2, "title": "B"}, {"id": 1, "title": "A"}], "meta": {"page": 1, "total": 2}}
```

Two things differ from Rails: blocks take `json` as their first argument, and templates see local variables, not `@posts`. The [Jbuilder README](https://github.com/shootingfly/jbuilder) has every method.

### Partials

Put fields that several templates share in the area's `partials/` folder. The first line names the variables it needs:

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
```

A missing partial, and a local that's missing or extra, don't compile.

## Water

Water writes HTML in Crystal:

```crystal [src/views/home/show_home.water]
h1 "Recent posts"
ul {
  posts.each do |post|
    li {
      a %|href="/posts/#{post.id}"|, post.title
    }
  end
}
```

::: warning Text is escaped, attributes aren't
`post.title` above is safe whatever it contains. The `%|...|` string is written as you give it, so put only values you control in it, such as an ID, or escape them with `HTML.escape`. More in [Security](/guide/security#escape-html).
:::

The [Water README](https://github.com/shootingfly/water) has every tag.

## ECR

ECR comes with Crystal. It's HTML with Crystal in `<% %>`:

```erb [src/views/posts/show_post.ecr]
<h1><%= h(post.title) %></h1>
<% comments.each do |comment| %>
  <p><%= h(comment.body) %></p>
<% end %>
```

```crystal
render engine: :ecr
```

::: warning ECR doesn't escape
Wrap everything that comes from a user in `h(...)`. Outside an action, use `HTML.escape`.
:::

`partial` puts another template in place. It sees the same variables, so there's nothing to pass:

```erb [src/views/posts/list_posts.ecr]
<% posts.each do |post| %>
  <%= partial "posts/partials/post" %>
<% end %>
```

Outside an action, write `Runcobo::Views.partial`.

## Layouts

A layout goes around a template, and calls `yield_content` where the page belongs. Layouts live in `src/views/layouts/`:

::: code-group

```crystal [application.water]
Water.new do
  doctype
  html %|lang="en"| {
    head {
      title "Blog"
    }
    body {
      yield_content
    }
  }
end
```

```erb [application.ecr]
<!doctype html>
<html>
  <body><%= yield_content %></body>
</html>
```

```crystal [api.jbuilder]
Jbuilder.new do |json|
  json.data do |json|
    yield_content
  end
end
```

:::

Name one for a single `render`, or for a class and everything that inherits from it:

```crystal
abstract class Blog::BaseAction < ::BaseAction
  layout "api"
end

abstract class Feeds < Blog::BaseAction
  layout nil   # none here
end
```

There's no layout unless you ask for one.

## Render to a string

`render_to_string` takes the same arguments and returns the result, for an email or a cache:

```crystal
html = render_to_string :digest, engine: :water, layout: nil
```

Outside an action, use `Runcobo.render_to_string "posts/digest"`, with a path from `src/views`.

## Change the defaults

For a site that's mostly HTML, make Water or ECR the default, once, in `src/app.cr` before the actions are loaded:

```crystal [src/app.cr]
Runcobo.views "src/views", engine: :water
Jbuilder.templates "src/views"   # only if you also have Jbuilder partials
```

The second line is what lets `json.partial!` find its files. With Jbuilder as the default, Runcobo adds it for you.

The first argument is the folder of templates. `layout_dir:` moves the layouts, which are in `<folder>/layouts` otherwise.
