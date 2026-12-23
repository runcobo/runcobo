---
description: Render JSON with Jbuilder and HTML with Water or ECR templates, using layouts and partials compiled into your app.
---

# Views

Runcobo renders templates with three engines:

- **[Jbuilder](https://github.com/shootingfly/jbuilder)** (`.jbuilder`) — builds JSON with a Ruby-like DSL.
- **[Water](https://github.com/shootingfly/water)** (`.water`) — writes HTML in plain Crystal.
- **[ECR](https://crystal-lang.org/api/ECR.html)** (`.ecr`) — Crystal's built-in templates: HTML or any text with `<%= %>` tags, like ERB.

Templates are **compiled into your binary**. Missing templates and layouts are compile errors, and you don't ship template files to production.

## Where templates live

Templates go in `src/views`, in a folder per [business area](/guide/project-structure#an-endpoint-and-its-files), named after their action: `:show_post` in `Posts` renders `src/views/posts/show_post.jbuilder`. Layouts go in `src/views/layouts`. The engine is Jbuilder unless you say otherwise. There's nothing to configure; [change the defaults](#configuration) only if you need to.

## Rendering

Call `render` with no arguments to render the template named after the action:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render   # → src/views/posts/show_post.jbuilder
    else
      not_found "post"
    end
  end
end
```

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

The template is compiled into the action's method, so it can use the **local variables** of its block (`post` and `comments` above), instance variables and the action's methods — including `store`.

### How the template is found

The action's class name, converted to `snake_case`, gives the path under the view root. `:show_post` in `Posts` is `Posts::ShowPost`:

| Action | `render` | `render :edit_post` | `render "posts/partials/post"` |
| --- | --- | --- | --- |
| `Posts::ShowPost` | `posts/show_post` | `posts/edit_post` | `posts/partials/post` |
| `Admin::Posts::ShowPost` | `admin/posts/show_post` | `admin/posts/edit_post` | `posts/partials/post` |
| `Home` | `home` | `edit_post` | `posts/partials/post` |

A name without `/` is looked up in the area's folder; a name with `/` is relative to the view root. The engine's extension (`.jbuilder`, `.water` or `.ecr`) is added for you.

### Options

```crystal
render status_code: 201
render :summary, layout: nil
render "dashboard", engine: :water
render "card", dir: "src/components"   # look in another directory
```

| Option | Description |
| --- | --- |
| `status_code:` | Response status (default `200`) |
| `layout:` | A layout name, or `nil` for none (default: inherited, see below) |
| `engine:` | `:jbuilder`, `:water` or `:ecr` (default: the configured engine) |
| `dir:` | Look up the template in this directory instead |
| `layout_dir:` | Look up the layout in this directory instead |

Jbuilder responses get `Content-Type: application/json`; Water and ECR responses get `text/html`.

## Configuration

The defaults fit a standard project. To change them, call `Runcobo.views` once, before any action is defined:

```crystal
Runcobo.views "src/views", engine: :water   # an HTML site: render uses Water
```

| Argument | Default | Description |
| --- | --- | --- |
| root | `src/views` | Where templates are looked up |
| `engine:` | `:jbuilder` | The engine `render` uses unless told otherwise: `:jbuilder`, `:water` or `:ecr` |
| `layout_dir:` | `<root>/layouts` | Where layouts are looked up |

Paths are relative to the project root (where you run `crystal build`). A second call is a compile error.

## Layouts

A layout wraps every template rendered with it. Set one with `layout` in a class — usually the base action, since layouts are inherited:

```crystal
abstract class Blog::BaseAction < ::BaseAction
  layout "api"   # src/views/layouts/api.jbuilder
end
```

```crystal [src/views/layouts/api.jbuilder]
Jbuilder.new do |json|
  json.data do |json|
    yield_content
  end
end
```

Rendering `json.id 1` through this layout produces `{"data":{"id":1}}`.

Override or disable the layout per class or per render:

```crystal
abstract class Feeds < Blog::BaseAction
  layout nil              # no layout for these actions

  get "/feed.xml", :show_feed do
    render layout: "export"  # or choose one for a single render
  end
end
```

By default (on `BaseAction`) there is no layout.

## Jbuilder

```crystal [src/views/posts/list_posts.jbuilder]
json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
  json.array!("comments", comments[post.id]? || [] of Blog::Store::ListCommentsForPostsRow) do |json, comment|
    json.partial! "comments/partials/comment", comment: comment
  end
end
json.meta do |json|
  json.page pagination.page
  json.per_page pagination.per_page
  json.total total
end
```

```json
{"posts":[{"id":2,"title":"B","body":"...","created_at":"...","comments":[]},{"id":1,"title":"A","body":"...","created_at":"...","comments":[...]}],"meta":{"page":1,"per_page":20,"total":2}}
```

### Partials

Extract repeated fragments into partials. A partial declares the locals it needs on its first line:

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

Render one with `json.partial!`, passing the locals — as `list_posts.jbuilder` above does:

```crystal
json.partial! "posts/partials/post", post: post
```

Partial paths are relative to the view root. Missing partials and missing or extra locals are compile errors.

Put an area's shared templates in its `partials/` folder, as above.

See the [Jbuilder README](https://github.com/shootingfly/jbuilder) for the full DSL.

## Water

The blog's home page lists recent posts in HTML:

```crystal [src/views/home/show_home.water]
h1 I18n.t("home.heading")
if posts.empty?
  para I18n.t("home.empty")
else
  ul {
    posts.each do |post|
      li {
        # Only the numeric id goes into the attribute; text content is escaped.
        a %|href="/posts/#{post.id}"|, post.title
        br
        small "#{I18n.l_date(post.created_at)} · #{I18n.t("home.comments", count: post.comments_count)}"
      }
    end
  }
end
```

::: warning Attributes are not escaped
Text passed to tags is **HTML-escaped**, so `a ..., post.title` is safe with untrusted input. Attribute strings such as `%|href="..."|` are output **as is**: interpolate only values you control, like the numeric id above, or escape them with `HTML.escape`. See [Escaping HTML](/guide/security#escaping-html).
:::

`:show_home` in `Home` renders it with `render engine: :water, layout: "application"`, so this layout wraps the page:

```crystal [src/views/layouts/application.water]
Water.new do
  doctype
  html %|lang="#{I18n.locale}"| {
    head {
      meta %|charset="utf-8"|
      meta %|name="viewport" content="width=device-width, initial-scale=1"|
      title I18n.t("layouts.title")
      style %q{ /* ... */ }
    }
    body {
      yield_content
    }
  }
end
```

See the [Water README](https://github.com/shootingfly/water) for the full DSL.

## ECR

ECR templates are HTML with Crystal in `<% %>` tags, so they can see the action's local variables like any other template:

```erb [src/views/posts/show_post.ecr]
<h1><%= h(post.title) %></h1>
<% comments.each do |comment| %>
  <p><%= h(comment.body) %></p>
<% end %>
```

```crystal
render engine: :ecr, layout: "application"   # src/views/layouts/application.ecr
```

A layout prints the page with `yield_content`:

```erb [src/views/layouts/application.ecr]
<!doctype html>
<html>
  <body><%= yield_content %></body>
</html>
```

Render a partial with `partial`, using a path relative to the view root, as `json.partial!` does. The partial is compiled in place, so it sees the template's variables and needs no locals:

```erb [src/views/posts/list_posts.ecr]
<% posts.each do |post| %>
  <%= partial "posts/partials/post" %>
<% end %>
```

```erb [src/views/posts/partials/post.ecr]
<article><h2><%= h(post.title) %></h2></article>
```

A missing partial is a compile error. Outside an action, write `Runcobo::Views.partial`.

::: warning ECR doesn't escape
`<%= %>` prints values as they are. Wrap anything that comes from a user in `h(...)`, which every action has, or `HTML.escape` outside an action. See [Escaping HTML](/guide/security#escaping-html).
:::

## Rendering to a string

`render_to_string` takes the same arguments as `render` but returns the output instead of writing the response — useful for emails, caching or embedding:

```crystal
get "/digest", :preview_digest do
  html = render_to_string :digest, engine: :water, layout: nil
  # hand `html` to your mailer, store it in a cache, ...
  render_json({length: html.bytesize})
end
```

Outside an action, use `Runcobo.render_to_string "path/name"` with a path relative to the view root.
