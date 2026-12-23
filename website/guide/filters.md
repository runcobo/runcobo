---
description: Run code before and after an action — protect one endpoint or a whole class, stop a request, and know the order filters run in.
---

# Filters

A filter is a method that runs before or after an action. Name it on the actions that need it:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    # anyone
  end

  post "/posts", :create_post, before: authenticate do
    # only with a token
  end
end
```

`before:` and `after:` take one method, or several that run in order: `before: [authenticate, load_account]`.

Typical `before` filters check a token, limit a client or set headers. `after` filters record that something happened.

## Stop a request

To refuse a request, send a response and return `byebye`:

```crystal [src/actions/base_action.cr]
private def authenticate
  unless signed_in?
    render_json({error: "unauthorized"}, status_code: 401)
    return byebye
  end
end
```

The action doesn't run, and neither do the remaining filters. Any other return value means "carry on". For a complete version that checks a token safely, see [Security](/guide/security#check-who-is-asking).

`before` filters run before the body is read, so refusing here is cheap: no large upload gets parsed for a stranger.

## Protect a whole class

Written at the top of a class, a filter runs for every action in it:

```crystal [src/actions/accounts.cr]
abstract class Accounts < Blog::BaseAction
  before authenticate
  after record_view

  get "/account", :show_account do
    # ...
  end

  get "/account/plans", :list_plans, skip: authenticate do
    # public
  end
end
```

`skip:` leaves out a filter for one action. When most of a class needs signing in, prefer this way round: a new action is protected unless you say otherwise.

Two mistakes don't compile:

- **A filter line below an action.** That action would miss it, which for `authenticate` is a hole nobody notices.

  ```text
  before authenticate must be written above the actions of Accounts; Accounts::ShowAccount would not get it
  ```

- **Skipping a filter that doesn't exist,** so renaming one can't silently leave it on.

There's no `only:` or `except:`. A list of names at the top goes stale, and hides whether the action you're reading is protected.

## Order

Filters run from the outside in:

1. those of the base class, `Blog::BaseAction`
2. those of the area's class, in the order written
3. the action's own `rate_limit:`
4. the action's own `before:`

Then the block runs, then `after` filters.

::: warning A class's filter can hide requests from an action's rate limit
Here, a request with a wrong token is refused in step 2 and never reaches the limit in step 3. **Failed attempts aren't counted**, so nothing slows down someone guessing tokens:

```crystal
abstract class Accounts < Blog::BaseAction
  before authenticate

  post "/account/password", :change_password, rate_limit: {to: 10, within: 1.minute} do
    # ...
  end
end
```

To count them, put the limit first. Either write `rate_limit to: 10, within: 1.minute` above `before authenticate`, or move the filter onto the action: `before: authenticate, rate_limit: {...}`.
:::

[Rate limiting](/guide/security#rate-limiting) covers what counts as a client and what a refused one gets.

### When `after` filters don't run

They run when the block reaches its end. They're skipped when a `before` filter stops the request, `validate` fails, the block uses `return`, or an exception is raised.

Uploaded temporary files are cleaned up in every case.

## In an action written as a class

The same filters are lines above `call`, and run in the order you write them, `rate_limit` included:

```crystal
class Posts::ExportPost < Posts
  get "/posts/:id/export"
  rate_limit to: 10, within: 1.minute
  before authenticate

  call do
    # ...
  end
end
```

## Filter or handler?

Filters belong to actions. For something that applies to every request, static files and unknown URLs included, write a [handler](/guide/server#write-a-handler).

Filters see the raw request: headers, `request.path`, `request.route_params`. Input is validated in the block, so load records there, after `validate`.
