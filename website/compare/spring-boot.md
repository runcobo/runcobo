---
description: Know Spring Boot? The same endpoint in both frameworks, what works differently in Runcobo, and a table of common jobs side by side.
---

# Runcobo for Spring Boot Developers

Creating a post in both:

```java [Spring Boot]
@PostMapping("/posts")
@ResponseStatus(HttpStatus.CREATED)
PostResponse create(@Valid @RequestBody CreatePostRequest req) {
  return PostResponse.from(posts.save(new Post(req.title(), req.body())));
}
```

```crystal [Runcobo]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post do
    input = validate(CreatePostContract)   # invalid input gets a 422 here
    post = store.create_post(title: input.title, body: input.body)
    render status_code: 201                # src/views/posts/create_post.jbuilder
  end
end
```

The rules for `title` and `body` are in the contract, `src/contracts/posts/create_post_contract.cr`. The [Quick Start](/guide/quick-start) builds an app like this from nothing.

## What's different

- **There's no application context.** Nothing is injected or scanned: the base action has methods such as `store`.
- **There are no entities or repositories.** You write named SQL queries, and each becomes a typed method.
- **A request record with annotations becomes a contract,** which also covers the path and the query.
- **A response DTO becomes a Jbuilder template,** a file named after the action.
- **The build is a native binary,** with no JVM to install on the server.

## Side by side

The jobs you already know in Spring Boot, and how you do them here. For more of the Runcobo side, see the [Cheat Sheet](/guide/cheatsheet). Compared: Spring Boot 4 with Spring MVC, Runcobo 3.7.

### Get going

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Create a project | start.spring.io, or your IDE's wizard | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | Maven or Gradle, on build | `shards install` (also builds `bin/cobo`) |
| Run in development | `./mvnw spring-boot:run` with DevTools | `bin/cobo dev` |
| List routes | Actuator `mappings` endpoint | `bin/cobo routes` |
| Run tests | `./mvnw test` | `bin/cobo test` |
| Open a console | JShell, outside the app | `bin/cobo console`, app loaded |

More: [Installation](/guide/installation) and [the `cobo` commands](/cli/).

### Take a request

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Declare a route | `@GetMapping("/posts/{id}")` | `get "/posts/:id", :show_post do` |
| Read a path variable | `@PathVariable Long id` | `required :id, Int64` in the contract |
| Read a query parameter | `@RequestParam int page` | `optional :page, Int32` in the contract |
| Read a JSON body | `@Valid @RequestBody CreatePostRequest req` | `input = validate(CreatePostContract)` |
| Required, not blank | `@NotBlank String title` | `required :title, String, filled: true` |
| Length | `@Size(max = 200)` | `max_size: 200` |
| Cross-field check | A class-level custom constraint | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | Both are `null` | `input.bio_present?` |
| When input is invalid | A `400` by default; shape it in a `@RestControllerAdvice`, or with `spring.mvc.problemdetails.enabled` | `422` with every error: `source`, `path`, `code`, `params` |

More: [Routing](/guide/routing) and [Contracts](/guide/contracts).

### Send a response

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Send JSON | Return an object; Jackson serializes it | `render` (template) or `render_json(value)` |
| Set the status | `@ResponseStatus` or `ResponseEntity.status(201)` | `status_code: 201` |
| Send no body | `ResponseEntity.noContent().build()` | `render_empty status_code: 204` |
| Send a file | `ResponseEntity<Resource>` | `render_file path, content_type:, filename:` |
| Shape the JSON | Response DTO + Jackson annotations | A `.jbuilder` file named after the action |
| Render HTML | Thymeleaf | ECR (`.ecr`) or Water (`.water`), compiled in |

More: [Responses](/guide/responses) and [Views](/guide/views).

### Around the endpoint

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Run code before an endpoint | `HandlerInterceptor#preHandle` | `before: authenticate` on an action |
| Stop the request | Return `false` from `preHandle` | Render, then `return byebye` |
| Protect a group of endpoints | Path patterns in `addInterceptors` or Spring Security rules | `before authenticate` at the top of the class |
| Map an exception to a status | `@ExceptionHandler` in a controller or `@ControllerAdvice` | `rescue_from` in a base action |
| Middleware | Servlet `Filter` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | The application context | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Rate limiting | Not built in; a library such as Bucket4j | `rate_limit: {to: 10, within: 1.minute}` on an action |
| CORS | `@CrossOrigin` or `addCorsMappings` | `Runcobo::CORSHandler.new(origins: [...])` |

More: [Filters](/guide/filters), [Error Handling](/guide/errors), [Server & Middleware](/guide/server) and [Security](/guide/security).

### Work with data

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Data access | Spring Data JPA entities and repositories | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `repo.findById(id)` → `Optional<Post>` | `store.get_post?(id:)` → row or `nil` |
| Use a transaction | `@Transactional` | `store.transaction do \|tx\| ... end` |
| Avoid N+1 queries | `JOIN FETCH` or `@EntityGraph` | One query with `ANY(...)`, then `group_by` |
| Create a migration | A new `V2__create_comments.sql`, named by hand | `bin/cobo db new create_comments` |
| Run migrations | Flyway runs on startup | `bin/cobo db migrate` |
| Turn a page number into an offset | Done for you | `Runcobo::Pagination.new(input.page, input.per_page)` |

More: [Database Access](/guide/database), [Migrations](/cli/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

### Go further

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Store a session | `HttpSession`, or Spring Session | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Queue a job | Quartz with `spring.quartz.job-store-type=jdbc`, or a broker | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Enqueue in a transaction | Outbox pattern, by hand | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Recurring jobs | `@Scheduled(cron = ...)` with `@EnableScheduling` | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Translate | `messageSource.getMessage("posts.title", null, locale)` | `I18n.t("posts.title")` |
| OpenAPI document | springdoc-openapi | Built in: `bin/cobo add openapi` |
| Swagger UI | `/swagger-ui.html` | `/docs`, while OpenAPI is on |
| Server-sent events | `SseEmitter` | `stream do \|events\| ... end` |
| WebSocket | `@EnableWebSocket` + a `WebSocketHandler` | `ws "/chat/:room"` |
| Take an upload | `@RequestParam MultipartFile file` | `upload("file")` |

More: [Cookies & Sessions](/guide/cookies), [Background Jobs](/guide/jobs), [Translations](/guide/i18n), [OpenAPI](/guide/openapi), [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

### Test and ship

| Task | Spring Boot | Runcobo |
| --- | --- | --- |
| Request test | `@WebMvcTest` + `MockMvc` | `dispatch("POST", "/posts", body, json_headers)` |
| Build for production | `./mvnw package` → a JAR to run on a JVM | `crystal build src/main.cr --release` → one native binary |
| Deploy scripts | Your own, or Buildpacks | `bin/cobo add deploy`, or `--docker` |

More: [Testing](/guide/testing) and [Deployment](/guide/deployment).
