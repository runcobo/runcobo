---
description: Test endpoints in memory against a real database, or run the whole app on a free port.
---

# Testing

Specs send a request through your app and look at the answer. There's no server and no network, but the database is real:

```crystal [spec/comments_spec.cr]
require "./spec_helper"

describe "POST /posts/:post_id/comments" do
  it "adds a comment" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")

    response = dispatch("POST", "/posts/#{post.id}/comments", %({"author":"Ada","body":"Nice"}), json_headers)

    response.status_code.should eq(201)
    JSON.parse(response.body)["author"].as_s.should eq("Ada")
    TEST_STORE.list_comments_for_post(post_id: post.id).size.should eq(1)
  end

  it "rejects an empty body" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")

    response = dispatch("POST", "/posts/#{post.id}/comments", %({"author":"Ada","body":""}), json_headers)

    response.status_code.should eq(422)
    error = JSON.parse(response.body)["errors"][0]
    error["path"].as_a.map(&.as_s).should eq(["body"])
    error["code"].as_s.should eq("filled")
  end
end
```

Run them with Crystal's own [`spec`](https://crystal-lang.org/reference/guides/testing.html), through `cobo`:

```sh
bin/cobo test --prepare                       # create or migrate the test database first
bin/cobo test
bin/cobo test spec/posts_spec.cr -- --verbose
```

`--prepare` is for the first time, and after a new migration.

## The spec helper

`cobo init` wrote `spec/spec_helper.cr`, with everything used above:

| | |
| --- | --- |
| `dispatch(method, path, body, headers)` | Sends a request through the app and returns an `HTTP::Client::Response` |
| `json_headers` | `Content-Type: application/json` |
| `TEST_STORE` | Your queries, on the test database, to set up and check data |
| `TEST_DB` | The connection, for plain SQL |

Add your own helpers there, such as headers with a token. Once you have tables, empty them before each example:

```crystal [spec/spec_helper.cr]
Spec.before_each do
  TEST_DB.exec "TRUNCATE posts, comments RESTART IDENTITY CASCADE"
end
```

Without a database, there's only `dispatch` and `json_headers`.

## Count the queries

The store can report each query, so a spec can prove that a list doesn't run [one per row](/guide/n-plus-one#prove-it-with-a-spec).

## Include logging and error handling

`dispatch` goes straight to your route handler. To test the whole chain, pass it:

```crystal
chain = HTTP::Server.build_middleware([
  Runcobo::LogHandler.new,
  Runcobo::ErrorHandler.new,
  Blog::RouteHandler.new(TEST_STORE),
  Runcobo::RouteNotFoundHandler.new,
] of HTTP::Handler)

dispatch("GET", "/missing", handler: chain).status_code.should eq(404)
```

## Against a real server

For connections that stay open, or anything about sockets, run the app on a free port. Add `require "runcobo/testing"` to the spec helper:

```crystal
Runcobo::Testing.serve([Blog::RouteHandler.new(TEST_STORE)] of HTTP::Handler) do |url|
  response = HTTP::Client.get(url.resolve("/posts"))
  response.status_code.should eq(200)
end
```

It stops when the block ends. There are helpers for [event streams and WebSockets](/guide/realtime#test-it).

## More to check

- [Jobs](/guide/jobs#test-jobs): what was enqueued, and running it.
- [OpenAPI](/guide/openapi#keep-it-true): with it on, every request in your specs is compared with your API document.
- In CI, also run `bin/cobo generate --check` and [`bin/cobo db verify`](/cli/database#check-that-rollbacks-work).
