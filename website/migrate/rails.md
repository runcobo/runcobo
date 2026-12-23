---
description: Coming from Ruby on Rails? How controllers, strong parameters, filters, Active Record, migrations and views map to Runcobo, with the same blog in both.
---

# Coming from Rails

A lot of Runcobo will feel like home: `before` and `after` filters, Jbuilder views, migrations, a console, and one command that runs the app.

Two things are different. **Crystal is compiled**, so types and templates are checked before the app runs. And **you write SQL** where Rails has Active Record.

This page follows one feature across, piece by piece. To look up a single Rails component, command or gem, use the [Component Map](/migrate/rails-map).

## A controller becomes a class of actions

In Rails, one controller holds the endpoints of a resource:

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

In Runcobo it's one class too. Each endpoint has its route, its name and its filters on one line:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)          # id is an Int64, or the client gets a 422
    if post = store.get_post?(id: input.id)     # nil when there's no such post
      comments = store.list_comments_for_post(post_id: post.id)
      render                                    # show_post.jbuilder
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

What to notice:

- **There's no `routes.rb`.** `bin/cobo routes` prints the full list.
- **There's no `only:` or `except:`.** An endpoint that needs a filter says `before: authenticate`. When the whole class has the filter, an endpoint opts out with `skip: authenticate`. See [Filters](/guide/filters).
- **Each endpoint is a small class of its own,** here `Posts::ShowPost` and `Posts::CreatePost`. Local variables stay inside it.

## Strong parameters become contracts

A contract lists every field with its type and its rules. It covers the path, the query and the body together:

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end
```

`input.title` is a `String`, already checked. Invalid input never reaches your code: the client gets a `422` that lists every problem.

There's nothing to `permit`, because undeclared fields are dropped. The JSON has no root key such as `post` unless you declare one. See [Contracts](/guide/contracts).

## Active Record becomes SQL

You write the queries you need, and `bin/cobo generate` turns each one into a typed method:

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);
```

```crystal
store.get_post?(id: 1)   # => Blog::Store::GetPostRow?, with a String title and a Time created_at
```

There are no associations. `post.comments` becomes a query of its own, and `Post.includes(:comments)` becomes [one query for the whole page of posts](/guide/n-plus-one). Every query the app runs is one you wrote.

The map's [Active Record section](/migrate/rails-map#data-active-record) covers the rest: `where`, `update`, transactions, validations and callbacks.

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

`bin/cobo db new create_posts` creates an empty one, named with the current UTC time. There's no `schema.rb`: code generation reads the migrations themselves. See [Migrations](/cli/database).

## Views are still Jbuilder

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

A template uses the action's local variables, here `post` and `comments`, so there are no `@instance` variables to set. A missing template or a misspelled variable is a compile error.

For HTML, [ECR](/guide/views#ecr) is Crystal's ERB, rendered with `render engine: :ecr`:

```erb [src/views/posts/list_posts.ecr]
<% posts.each do |post| %>
  <%= partial "posts/partials/post" %>
<% end %>
```

```erb [src/views/posts/partials/post.ecr]
<article><h2><%= h(post.title) %></h2></article>
```

::: warning ECR doesn't escape for you
Unlike ERB, `<%= %>` prints the value as it is. Wrap anything a user typed in `h(...)`. Or use [Water](/guide/views#water), which writes HTML in Crystal and escapes text for you.
:::

An ECR partial sees the template's variables, so it takes no locals.

## Habits to change

- **Return `nil`, don't rescue.** `get_post?` gives `nil` for a missing row, and you render the `404`.
- **Set variables, not environments.** There's no `config/environments`. Configuration comes from environment variables, which `cobo dev`, `cobo test` and your deploy set. See [`runcobo.yml`](/cli/configuration).
- **Require, don't autoload.** `src/app.cr` loads the app. `require "./actions/**"` and `require "./contracts/**"` pick up new files.
- **Write `session.set :user_id, user.id`** and read it with `session.get?(:user_id, Int64)`. Sessions live in an encrypted cookie only. There's no CSRF token: an action that uses `session` on a form submission refuses requests from other sites, by their `Sec-Fetch-Site` header. See [Cookies & Sessions](/guide/cookies).
- **Expect a build after each save.** `cobo dev` rebuilds the app, and keeps the last working version running if the new one doesn't compile.

## Next steps

- Build the same blog from nothing in the [tutorial](/guide/example).
- Moving an existing app? The [Component Map](/migrate/rails-map#migrating-with-an-ai-assistant) ends with an order of work, for you or for an AI assistant.
