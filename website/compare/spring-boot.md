---
description: Spring Boot → Runcobo, section by section. Find the Spring Boot way you know and read the Runcobo way next to it.
outline: [2, 2]
---

# Spring Boot → Runcobo Cheat Sheet

Every row is one job, the Spring Boot way and the Runcobo way. Sections follow the [Runcobo Cheat Sheet](/guide/cheatsheet), so the two pages line up. Compared: Spring Boot 4 with Spring MVC, Runcobo 3.7.

## New project

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Create | start.spring.io, or your IDE's wizard | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | Maven or Gradle, on build | `shards install` (also builds `bin/cobo`) |
| Pick a database | Add a driver dependency | `bin/cobo init` (PostgreSQL), or `--database mysql`, `sqlite`, `none` |
| Run in development | `./mvnw spring-boot:run` with DevTools | `bin/cobo dev` |

See [Installation](/guide/installation).

## Commands

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Run and restart on change | `./mvnw spring-boot:run` + DevTools | `bin/cobo dev` |
| List routes | Actuator `mappings` endpoint | `bin/cobo routes` |
| Run tests | `./mvnw test` | `bin/cobo test` |
| Migrate | Flyway runs on startup | `bin/cobo db migrate` |
| Generate data-access code | Spring Data derives repositories at startup | `bin/cobo generate` |
| Open a console | JShell, outside the app | `bin/cobo console`, app loaded |
| Run a script with the app | A `CommandLineRunner` | `bin/cobo runner FILE` |
| Run a project task | A Gradle or Maven task | `bin/cobo task run NAME`, from `runcobo.yml` |

See the [CLI reference](/cli/).

## An endpoint's files

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Group code | By layer or by feature package | By business area: `src/actions/posts.cr` |
| One endpoint | A method on a controller class | `post "/posts", :create_post do` in that file |
| Its input | A request DTO record | `src/contracts/posts/create_post_contract.cr` |
| Its JSON | A response DTO serialized by Jackson | `src/views/posts/create_post.jbuilder` |
| Wiring | Component scanning | `require "./actions/**"` and `"./contracts/**"` in `src/app.cr` |

See [Project Structure](/guide/project-structure).

## Action

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Handle a request | `@PostMapping` method in a `@RestController` | `post "/posts", :create_post do ... end` in `Posts` |
| Read typed input | `@Valid @RequestBody CreatePostRequest req` | `input = validate(CreatePostContract)` |
| Read a header | `@RequestHeader("X-Key") String key` | `request.headers["X-Key"]?` |
| Raw body | `@RequestBody String body` | `raw_body` |
| Get a service | Constructor injection | `store` and other methods on the base action |
| Request ID | Add your own filter or tracing | `request.request_id`, also sent as `X-Request-Id` |
| Full URL | `ServletUriComponentsBuilder.fromCurrentRequest()` | `request.url`, with the scheme and host from trusted proxies |

```java
// Spring Boot
@PostMapping("/posts")
@ResponseStatus(HttpStatus.CREATED)
PostResponse create(@Valid @RequestBody CreatePostRequest req) {
  return PostResponse.from(posts.save(new Post(req.title(), req.body())));
}
```

```crystal
# Runcobo
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201   # → create_post.jbuilder
  end
end
```

See [Actions](/guide/actions).

## Routes

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Declare | `@GetMapping("/posts/{id}")` | `get "/posts/:id", :show_post do` |
| Other methods | `@PostMapping`, `@PutMapping`, `@PatchMapping`, `@DeleteMapping` | `post`, `put`, `patch`, `delete`, `options`, `head` |
| Prefix | `@RequestMapping("/posts")` on the class | Write the full path on each action |
| Path variable | `@PathVariable Long id` | `required :id, Int64` in the contract |
| Query parameter | `@RequestParam int page` | `optional :page, Int32` in the contract |
| WebSocket | `@EnableWebSocket` + a `WebSocketHandler` | `ws "/chat/:room"` |
| Health check | Actuator `/actuator/health` | `GET /healthcheck`, built in |

See [Routing](/guide/routing).

## Contract

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Declare input | A record with Bean Validation annotations | `schema do ... end` in a `RequestValidation::Contract` |
| Required, not blank | `@NotBlank String title` | `required :title, String, filled: true` |
| Length | `@Size(max = 200)` | `max_size: 200` |
| Number range | `@Min(1) @Max(100)` | `gteq: 1, lteq: 100` |
| Fixed values | An `enum` type | `allowed_values: ["newest", "oldest"]` |
| Optional | A nullable field | `optional :title, String` → `String?` |
| Nested object | `@Valid AddressRequest shipping` | `required :shipping, AddressContract` |
| Cross-field check | A class-level custom constraint | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | Both are `null` | `input.bio_present?` |
| On failure | `MethodArgumentNotValidException`, shaped by your `@RestControllerAdvice` or `spring.mvc.problemdetails.enabled` | `422` with every error: `source`, `path`, `code`, `params` |
| Custom error body | `@ExceptionHandler(MethodArgumentNotValidException.class)` | Override `render_validation_errors` in the base action |

See [Request Contracts](/guide/contracts).

## Responses

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| JSON | Return an object; Jackson serializes it | `render` (template) or `render_json(value)` |
| Status | `@ResponseStatus` or `ResponseEntity.status(201)` | `status_code: 201` |
| Text | Return a `String` with `text/plain` | `render_plain "pong"` |
| File | `ResponseEntity<Resource>` | `render_file path, content_type:, filename:` |
| Redirect | `"redirect:/posts"` or a `302` `ResponseEntity` | `redirect "/posts"` |
| No body | `ResponseEntity.noContent().build()` | `render_empty status_code: 204` |
| Header | `ResponseEntity.ok().header(...)` | `response.headers[...]`, before rendering |

See [Responses](/guide/responses).

## Filters

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Run before handlers | `HandlerInterceptor#preHandle` | `before: authenticate` on an action |
| Run after | `postHandle` / `afterCompletion` | `after: record_view` on an action |
| Stop the request | Return `false` from `preHandle` | Render, then `return byebye` |
| Protect a group | Path patterns in `addInterceptors` or Spring Security rules | `before authenticate` at the top of the class |
| Exempt one endpoint | `excludePathPatterns` | `skip: authenticate` on the action |

See [Filters](/guide/filters).

## SQL queries

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Data access | Spring Data JPA entities and repositories | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `repo.findById(id)` → `Optional<Post>` | `store.get_post?(id:)` → row or `nil` |
| Must exist | `.orElseThrow()` | `store.get_post(id:)` raises if missing |
| Custom query | `@Query("...")` on the repository | `-- name: ListPosts :many`, checked by `bin/cobo generate` |
| Rows changed | `@Modifying` query returning `int` | `:execrows` → `Int64` |
| Transaction | `@Transactional` | `store.transaction do \|tx\| ... end` |
| N+1 | `JOIN FETCH` or `@EntityGraph` | One query with `ANY(...)`, then `group_by` |
| SQL log | `spring.jpa.show-sql` | `Runcobo::QueryLog.observer` |

See [Database Access](/guide/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

## Migrations

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Tool | Flyway or Liquibase | dbmate, through `bin/cobo db` |
| File | `db/migration/V2__create_comments.sql` | `db/migrations/20261204093547_create_comments.sql` |
| New migration | A new `V2__create_comments.sql`, named by hand | `bin/cobo db new create_comments` |
| Rollback | A new migration | `-- migrate:down` in the same file; `bin/cobo db rollback` |
| Status | `flyway info` | `bin/cobo db status` |
| Check rollbacks | — | `bin/cobo db verify` |

See [Migrations](/cli/database).

## Templates

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| JSON shape | Response DTO + Jackson annotations | A `.jbuilder` file named after the action |
| Reuse a shape | A shared DTO | `json.partial! "posts/partials/post", post: post` |
| HTML | Thymeleaf | ECR (`.ecr`) or Water (`.water`), compiled in |
| HTML partial | A Thymeleaf fragment with `th:replace` | `<%= partial "posts/partials/post" %>`, sees the template's variables |
| Escape HTML | `th:text` escapes | Water escapes text; in ECR write `<%= h(post.title) %>` |
| Layout | Thymeleaf Layout Dialect | `layout "application"` and `yield_content` |
| Missing template | Error at request time | Compile error |

See [Views](/guide/views).

## I18n

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Declare locales | `messages.properties`, `messages_zh_CN.properties` | `Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])` |
| Files | `src/main/resources/messages*.properties` | `config/locales/app.<locale>.yml` |
| Translate | `messageSource.getMessage("posts.title", null, locale)` | `I18n.t("posts.title")` |
| Arguments | `{0}` positional | `%{author}` named, checked at compile time |
| Plurals | `MessageFormat` choice patterns | `zero`/`one`/`other` keys + `count:` |
| Pick the locale | `LocaleResolver` (Accept-Language by default) | `I18n.locale = request.preferred_locale(...)` in a `before` filter |
| Missing key | `NoSuchMessageException` at runtime | Compile error |

See [Translations (I18n)](/guide/i18n).

## Background jobs

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Run later, in memory | `@Async` with `@EnableAsync` | — |
| Durable queue | Quartz with `spring.quartz.job-store-type=jdbc`, or a broker | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Define a job | A Quartz `Job`, or a message listener | `class X < Slate::Job` with `def perform(post_id : Int64)` |
| Enqueue in a transaction | Outbox pattern, by hand | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Delay | Quartz trigger start time | `Job.set(wait: 10.minutes).enqueue(...)` |
| Retries | Spring Retry or your own | `retry 5`, `retry_on`, `discard_on` |
| Recurring | `@Scheduled(cron = ...)` with `@EnableScheduling` | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Run workers | Same JVM | `bin/cobo runner src/worker.cr`, or inside the web process |
| Dashboard | Your own | `/jobs`, mounted by `bin/cobo add queue` |

See [Background Jobs](/guide/jobs).

## Pagination

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Read page input | `Pageable pageable` | `optional :page, Int32` + `optional :per_page, Int32` |
| Query | `repo.findAll(pageable)` → `Page<Post>` | `store.list_posts(row_limit:, row_offset:)` |
| Offset math | Done for you | `Runcobo::Pagination.new(input.page, input.per_page)` |
| Cursor pages | Spring Data's `ScrollPosition.keyset()` and `Window` | `Runcobo::CursorPagination.new(input.cursor, input.per_page)`, then `cursor.get?(:id, Int64)` and `cursor.next(rows) { \|row\| {id: row.id} }` |
| Total | `page.getTotalElements()` | A `COUNT(*)` query |

See [Pagination](/guide/pagination).

## OpenAPI

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Library | springdoc-openapi | Built in: `bin/cobo add openapi` |
| Generate | At runtime, from controllers | `bin/cobo openapi`, no app or database needed |
| Describe a field | `@Schema(description = "...")` | `field :title, desc: "...", eg: "..."` in an `openapi` block |
| Describe an endpoint | `@Operation(summary = "...")` | `summary "..."` in the action's `openapi` block |
| Swagger UI | `/swagger-ui.html` | `/docs`, while OpenAPI is on |

See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Session | `HttpSession`, or Spring Session | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Set a cookie | `ResponseCookie` | `cookies.set :name, value` |
| Read a cookie | `@CookieValue("name")` | `cookies.get?(:name)`, or `cookies.encrypted.get?(:name)` |
| Signed token | Your own HMAC, or JWT | `Runcobo::MessageVerifier#generate` / `verify?` |
| Encrypted token | Your own | `Runcobo::MessageEncryptor` |

See [Cookies & Sessions](/guide/cookies).

## Security

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Authentication | Spring Security filter chain | A `before` filter on a base action |
| CORS | `@CrossOrigin` or `addCorsMappings` | `Runcobo::CORSHandler.new(origins: [...])` |
| CSRF | On by default in Spring Security | Automatic when an action uses `session` on a non-GET request; otherwise check `Origin` in a `before` filter |
| Security headers | Spring Security defaults | Set them in a `before` filter |
| Behind a proxy | `server.forward-headers-strategy` | `Runcobo::ProxyConfig.new(trusted_proxies: [...])` |
| Rate limiting | Not built in; a library such as Bucket4j | `rate_limit: {to: 10, within: 1.minute}` on an action |

See [Security](/guide/security).

## Server

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Server | Embedded Tomcat | Crystal's `HTTP::Server`, `Runcobo.start` |
| Port | `server.port=8080` | `PORT=8080`, or `Runcobo.start(port: 8080)` |
| Middleware | Servlet `Filter` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | The application context | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Map an exception to a status | `@ExceptionHandler` in a controller or `@ControllerAdvice` | `rescue_from` in a base action |
| Unhandled error | `/error` | `Runcobo::ErrorHandler`, optionally with a block |
| Failing service | Resilience4j's `@CircuitBreaker` | `Runcobo::CircuitBreaker.new("payments").call { ... }` |
| Static files | `src/main/resources/static` | `Runcobo::StaticFiles.new("/assets", directory: "public")` |
| Log level | `logging.level.*` | `Log.setup_from_env` + `LOG_LEVEL` |

See [Server & Middleware](/guide/server).

## Real-time and uploads

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Server-sent events | `SseEmitter` | `stream do \|events\| ... end` |
| WebSocket | `WebSocketHandler` | `websocket do \|socket\| ... end` on a `ws` route |
| Upload | `@RequestParam MultipartFile file` | `upload("file")` |
| Size limit | `spring.servlet.multipart.max-file-size` | Override `max_request_body_size` on the action |

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Settings | `application.yml` and profiles | Environment variables; `runcobo.yml` for `cobo` |
| Secrets | Environment or a config server | Environment variables |
| Build | `./mvnw package` → a JAR to run on a JVM | `crystal build src/main.cr --release` → one native binary |
| Native image | GraalVM, with build-time reflection setup | The normal build |
| Deploy scripts | Your own, or Buildpacks | `bin/cobo add deploy`, or `--docker` |
| Migrate in production | Flyway on startup | `bin/cobo db migrate production` |
| Console or task in production | The jar with the production profile | `bin/cobo console production`, `bin/cobo task run NAME production` |

See [Deployment](/guide/deployment).

## Testing

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Request test | `@WebMvcTest` + `MockMvc` | `dispatch("POST", "/posts", body, json_headers)` |
| Full app | `@SpringBootTest` | `dispatch` through `Blog::RouteHandler`, with `TEST_STORE` |
| Test database | Testcontainers or an in-memory database | `bin/cobo test --prepare` |
| Jobs | Your own | `Slate::Testing.capture` |

See [Testing](/guide/testing).
