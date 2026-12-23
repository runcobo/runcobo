---
description: Get the visitor's real IP address, scheme and host when your app runs behind a load balancer.
---

# Behind a Proxy

A load balancer or nginx sits between the visitor and your app, so every request seems to come from it. Tell Runcobo which proxies are yours, and it reads the real address from their headers:

```crystal [src/main.cr]
Runcobo.start(
  handlers: handlers,
  proxy_config: Runcobo::ProxyConfig.new(
    trusted_proxies: ["10.0.0.0/8", "127.0.0.1", "::1"],
  ),
)
```

Entries are IP addresses or ranges. An invalid one stops the app at startup.

::: warning Trust only your own proxies
Until you list one, Runcobo ignores every `X-Forwarded-*` header, because anyone can send them. If you trust a range that visitors can reach, they can claim any address, and get around [rate limits](/guide/security#rate-limiting).
:::

## What you get

| Method | Example |
| --- | --- |
| `request.remote_ip` | `"203.0.113.7"` |
| `request.url` | `"https://api.example.com/posts?page=2"` |
| `request.base_url` | `"https://api.example.com"` |
| `request.scheme`, `request.ssl?` | `"https"`, `true` |
| `request.host`, `request.port` | `"api.example.com"`, `443` |

For a link the visitor can open, use `request.url`. The standard library's `request.uri` and `request.host_with_port` describe only what reached your app, which can be an internal address.

`remote_ip` can be `nil`, over a Unix socket or in a spec that uses `dispatch`.

## Which headers are read

Only from an address you trust:

| Header | Sets |
| --- | --- |
| `X-Forwarded-For` | `remote_ip`: the last address in the list that isn't one of your proxies |
| `X-Forwarded-Proto` | `scheme` |
| `X-Forwarded-Host` | `host` and `port` |
| `X-Forwarded-Port` | `port` |

A malformed value is ignored.

Some providers use a header of their own, such as `CF-Connecting-IP` or `Fly-Client-IP`. Name it:

```crystal
Runcobo::ProxyConfig.new(
  trusted_proxies: ["10.0.0.0/8"],
  client_ip_header: "Fly-Client-IP",
)
```
