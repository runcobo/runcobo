---
description: Coming from Ruby on Rails? How controllers, strong parameters, filters, Active Record, migrations and views map to Runcobo, explained with the blog's code.
---

# Coming from Rails

Runcobo will feel familiar: actions with `before` and `after` filters, Jbuilder views, migrations, a console and one command to run the app. The big differences come from Crystal being compiled — input types, templates and SQL are checked before the app runs — and from Runcobo using SQL instead of Active Record.

This page explains the main ideas with code from the [example blog](/guide/example). For every Rails component, command and common gem with its replacement, see the [Rails → Runcobo Map](/migrate/rails-map).

## A controller becomes a class of actions

In Rails, one controller holds every endpoint for a resource:

```ruby [app/controllers/posts_controller.rb]
class PostsController < ApplicationController
  before_action :authenticate, only: [:create]

  def show
    @post = Post.find(params[:id])
    @comments = @post.comments
  rescue ActiveRecord::RecordNotFound
    render json: {error: "post_not_found"}, status: :not_found
  end

  def create
    post = Post.create!(params.require(:post).permit(:title, :body))
    render json: post, status: :created
  end
end
```

In Runcobo, the endpoints of a resource are one class too. Each is written with its route, its name and its filters:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)          # id is an Int64, or the client gets a 422
    if post = store.get_post?(id: input.id)     # nil when not found: no exception
      comments = store.list_comments_for_post(post_id: post.id)
      render                                    # → show_post.jbuilder
    else
      not_found "post"                          # a 404, from Blog::BaseAction
    end
  end

  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

There's no `only:`/`except:` on filters: the action says itself what it needs, with `before: authenticate`, or `skip: authenticate` when the whole class has it. The methods aren't public methods of one object, though: each action is a small class of its own (`Posts::CreatePost`), so a local variable stays in its action. See [Filters](/guide/filters).

## Strong parameters become contracts

A contract declares every field, its type and its constraints, and covers the path, query and body together:

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end
```

`input.title` is a `String`, not a value you still have to check. Invalid input never reaches your code: the client gets a `422` listing every problem. Undeclared fields are dropped, so there's nothing to `permit`. JSON isn't wrapped in a root key unless you declare one.

## Active Record becomes SQL

Instead of models, you write the queries you need, and `bin/cobo generate` turns each into a typed method:

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);
```

```crystal
store.get_post?(id: 1)   # => Blog::Store::GetPostRow? — title is a String, created_at a Time
```

There are no associations: `post.comments` becomes its own query, and `Post.includes(:comments)` becomes [one batch query](/guide/n-plus-one) for a whole page of posts. Nothing is loaded behind your back, so every query is one you wrote. The [Map's Active Record section](/migrate/rails-map#data-active-record) translates the rest — `where`, `update`, transactions, validations and callbacks.

## Migrations are SQL

```sql [db/migrations/20261204093012_create_posts.sql]
-- migrate:up
CREATE TABLE posts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  title text NOT NULL,
  body text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- migrate:down
DROP TABLE posts;
```

`bin/cobo db new create_posts` writes an empty one named with the current UTC time. There's no `schema.rb`: the migrations are the schema, and code generation reads them directly. See [Migrations](/cli/database).

## Views

Jbuilder templates look like Rails', with explicit locals for partials:

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

They can use the local variables of the action (`post` and `comments` above) — there are no `@instance` variables to pass. A missing template or a typo in a variable is a compile error.

For HTML, [ECR](/guide/views#ecr) is Crystal's ERB, rendered with `render engine: :ecr`. Unlike ERB it doesn't escape `<%= %>`, so wrap user input in `h(...)`, and a partial sees the template's variables instead of taking locals:

```erb [src/views/posts/list_posts.ecr]
<% posts.each do |post| %>
  <%= partial "posts/partials/post" %>
<% end %>
```

```erb [src/views/posts/partials/post.ecr]
<article><h2><%= h(post.title) %></h2></article>
```

[Water](/guide/views#water) is the other HTML option: templates written in Crystal, with text escaped for you.

## What's different

- **No environments in the app.** Configuration comes from environment variables, which `cobo dev`, `cobo test` and your deploy set — see [`runcobo.yml`](/cli/configuration).
- **No autoloading.** `src/app.cr` requires the app; `require "./actions/**"` and `require "./contracts/**"` pick up every action and contract.
- **`session` and `cookies` use `get`/`set`.** `session.set :user_id, user.id` and `session.get?(:user_id, Int64)`, stored in an encrypted cookie only. There are no CSRF tokens: using `session` on a form submission refuses cross-site requests by `Sec-Fetch-Site`, as Rails now does by default. See [Cookies & Sessions](/guide/cookies).
- **Exceptions aren't control flow.** Lookups return `nil`; render the `404` yourself.
- **Compile, then run.** `cobo dev` rebuilds on every save and keeps the old version running if the new one doesn't compile.

Next: the [complete blog example](/guide/example) walks through the whole application.
