---
description: Push updates to browsers with server-sent events, talk both ways with WebSockets, and reach every client across processes.
---

# Real-time

Two ways to keep a connection open and send data as it happens:

| | Server-sent events | WebSockets |
| --- | --- | --- |
| Who talks | The server | Both sides |
| Route | `get` | `ws` |
| In the action | `stream do \|events\|` | `websocket do \|socket\|` |
| In the browser | `EventSource`, which reconnects by itself | `WebSocket` |
| Good for | Notifications, feeds, progress | Chat, games, editing together |

If only the server talks, choose events. They're plain HTTP and pass through proxies.

Both run inside an ordinary action. Filters and `validate` come first, so a request that isn't allowed gets a normal `401` or `422` and no connection opens.

## Server-sent events

This sends a post's number of comments every 5 seconds. It uses a contract with `id`, and a query named `CountCommentsForPost`:

```crystal [src/actions/posts.cr]
get "/posts/:id/events", :watch_post do
  input = validate(WatchPostContract)
  stream do |events|
    while events.wait(5.seconds)
      events.send store.count_comments_for_post(post_id: input.id).total.to_s, event: "comments"
    end
  end
end
```

```js
const source = new EventSource("/posts/1/events")
source.addEventListener("comments", (e) => console.log(e.data))
```

`events.wait` pauses, and returns `false` once the client leaves or the server stops, which ends the loop.

| | |
| --- | --- |
| `events.send(data, event:, id:, retry:)` | Send an event. Returns `false` if the stream is closed |
| `events.wait(span)` | Pause. `true` while the stream is open |
| `events.on_close { ... }` | Clean up when it closes |
| `events.closed?` | Has it closed? |
| `events.comment(text)` | Send something clients ignore |

Runcobo sends a comment every 15 seconds of silence, so proxies don't close the connection and lost clients are noticed. Change it with `stream(heartbeat: 30.seconds)`.

Each client takes a connection and a fiber, which is cheap. A database connection isn't: finish the query before you `wait`.

## WebSockets

```crystal [src/actions/chat.cr]
abstract class Chat < Blog::BaseAction
  ws "/chat/:room", :join_room, before: authenticate do
    input = validate(JoinRoomContract)
    websocket do |socket|
      socket.send "joined #{input.room}"
      socket.on_message { |message| socket.send message.upcase }
      socket.on_close { |code, reason| } # clean up here
    end
  end
end
```

```js
const socket = new WebSocket("ws://localhost:3000/chat/lobby")
socket.onmessage = (e) => console.log(e.data)
socket.onopen = () => socket.send("hello")
```

`socket` is Crystal's [`HTTP::WebSocket`](https://crystal-lang.org/api/HTTP/WebSocket.html). Set up `on_message`, `on_binary` and `on_close` in the block. After it, Runcobo reads messages until the connection closes.

A `ws` route answers only WebSocket requests, so a `get` can share its path. An exception in the block is logged, and closes the socket with code `1011`.

## Who is connecting?

A browser can't add an `Authorization` header to either kind of connection. Use a cookie, or a short-lived token in the address:

```crystal
private def authenticate
  token = request.headers["Authorization"]?.try(&.lchop?("Bearer ")) || request.query_params["token"]?
  unless token && valid_token?(token)
    render_json({error: "unauthorized"}, status_code: 401)
    return byebye
  end
end
```

The access log leaves out query strings, so the token isn't recorded there. If a cookie decides, check the `Origin` header too: CORS doesn't cover WebSockets.

## Send to many clients

`stream` and `websocket` talk to one client. To tell everyone who is watching a post, you need something in between that knows who is listening. In one process, a small hub is enough:

```crystal [src/web/hub.cr]
# Delivers messages published on a topic to every subscriber of that topic.
class Blog::Hub
  @subscribers = {} of String => Array(Channel(String))
  @mutex = Mutex.new

  def subscribe(topic : String) : Channel(String)
    channel = Channel(String).new(16)
    @mutex.synchronize { (@subscribers[topic] ||= [] of Channel(String)) << channel }
    channel
  end

  def unsubscribe(topic : String, channel : Channel(String)) : Nil
    @mutex.synchronize { @subscribers[topic]?.try &.delete(channel) }
    channel.close
  end

  def publish(topic : String, message : String) : Nil
    channels = @mutex.synchronize { @subscribers[topic]?.try(&.dup) || [] of Channel(String) }
    channels.each do |channel|
      select
      when channel.send(message)
      else
        # A subscriber that isn't keeping up misses this message instead of blocking everyone.
      end
    rescue Channel::ClosedError
    end
  end
end
```

Create one in `main.cr` and hand it to actions as `hub`, the way [dependencies](/guide/server#dependency-injection) work. Require `./web/hub` in `src/app.cr` before `./web/handlers`.

Listen in the stream:

```crystal [src/actions/posts.cr]
get "/posts/:id/events", :watch_post do
  input = validate(WatchPostContract)
  topic = "post:#{input.id}"
  stream do |events|
    updates = hub.subscribe(topic)
    events.on_close { hub.unsubscribe(topic, updates) }
    while message = updates.receive?
      events.send message, event: "comment"
    end
  end
end
```

Publish where the data changes:

```crystal [src/actions/comments.cr]
if comment = store.create_comment?(post_id: input.post_id, author: input.author.strip, body: input.body)
  hub.publish("post:#{input.post_id}", {author: comment.author, body: comment.body}.to_json)
  render status_code: 201
end
```

When the client leaves, `on_close` unsubscribes, `receive?` returns `nil` and the loop ends.

### Across processes

With several processes, a message must reach the clients of all of them. PostgreSQL can carry it, with `LISTEN` and `NOTIFY`. Each process listens, and feeds its own hub:

```crystal [src/main.cr]
PG.connect_listen(ENV["DATABASE_URL"], "blog_events") do |notification|
  topic, _, message = notification.payload.partition('\t')
  hub.publish(topic, message)
end
```

To publish, run a query instead of calling the hub. It counts the notifications, because sqlc needs a column to return:

```sql [db/queries/events.sql]
-- name: NotifyEvent :one
SELECT count(*) AS sent FROM (SELECT pg_notify('blog_events', sqlc.arg(payload)::text)) AS notified;
```

```crystal
store.notify_event(payload: "post:#{input.post_id}\t#{message}")
```

A payload can be at most 8000 bytes, so for anything big send an ID and let the listener load the rest. For channels, presence and a client library that speaks ActionCable, see [cable-cr/cable](https://github.com/cable-cr/cable).

## Behind nginx

Long connections need a long read timeout, and WebSockets need two headers:

```nginx
# in the http block
map $http_upgrade $connection_upgrade {
  default upgrade;
  ''      close;
}

# in the server block
location / {
  proxy_pass http://app;
  proxy_http_version 1.1;
  proxy_set_header Upgrade $http_upgrade;
  proxy_set_header Connection $connection_upgrade;
  proxy_read_timeout 1h;
}
```

Event streams already ask nginx not to buffer them.

## Shutdown

When the server stops, event streams close and `events.wait` returns `false`. WebSockets get the close code `1001`. The server then waits for them like for [any other request](/guide/server#shutting-down). `EventSource` reconnects by itself; a WebSocket client should do so when it sees `1001`.

## Test it

`Runcobo::Testing` runs your app on a free port and connects to it. Add `require "runcobo/testing"` to `spec/spec_helper.cr`, after `require "spec"`:

```crystal [spec/watch_post_spec.cr]
require "./spec_helper"

describe "GET /posts/:id/events" do
  it "sends new comments" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")
    Runcobo::Testing.serve([Blog::RouteHandler.new(TEST_STORE, Blog::Hub.new)] of HTTP::Handler) do |url|
      events = Runcobo::Testing::EventSource.open(url.resolve("/posts/#{post.id}/events"))

      HTTP::Client.post(url.resolve("/posts/#{post.id}/comments"),
        headers: HTTP::Headers{"Content-Type" => "application/json"},
        body: %({"author":"Ada","body":"Nice"}))

      comment = events.receive
      comment.event.should eq("comment")
      JSON.parse(comment.data)["author"].should eq("Ada")
      events.close
    end
  end
end
```

| | |
| --- | --- |
| `EventSource.open(url, headers)` | `status_code`, `headers`, `receive(timeout)`, `ended?`, `close` |
| `WebSocketClient.open(url, headers)` | `send`, `receive(timeout)`, `closed` (the close code), `close`. Raises `Socket::Error` if it's refused |

`receive` raises `Runcobo::Testing::Timeout` after 5 seconds, so a missing message fails the spec instead of hanging it.
