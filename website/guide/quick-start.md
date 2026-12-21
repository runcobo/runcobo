---
description: Build a small JSON API with Runcobo in five minutes — routes, typed input, templates, validation errors.
---

# Quick Start

In this guide you'll build a tiny notes API: create a note, list notes, and fetch one by ID. Along the way you'll see routes, request contracts, templates and automatic validation errors. Notes are kept in memory, so there's no database to set up — [Database Access](/guide/database) shows the same ideas on PostgreSQL.

You'll need Crystal installed — see [Installation](/guide/installation).

## 1. Create the project

```sh
crystal init app notebook
cd notebook
```

Add Runcobo to `shard.yml` and install it:

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.6
```

```sh
shards install
bin/cobo init --database none
```

`cobo init` writes the [standard layout](/guide/project-structure): `src/app.cr` loads the application, `src/main.cr` starts it, and `src/actions/base_action.cr` defines `Notebook::BaseAction`, the base of every action. `--database none` leaves the database out.

## 2. Write the endpoints

Each endpoint is an action, its contract and its template, side by side in one business area: `src/actions/notes/`. `src/app.cr` already requires everything under `src/actions/`.

The notes themselves live in the area's `support.cr`:

```crystal [src/actions/notes/support.cr]
# Notes are kept in memory for this example.
module Notes
  record Note, id : Int64, title : String, body : String?

  NOTES = [] of Note
end
```

Creating a note — the contract says what a client may send:

```crystal [src/actions/notes/create_note_contract.cr]
class Notes::CreateNoteContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
    optional :body, String, nullable: true
  end
end
```

```crystal [src/actions/notes/create_note.cr]
class Notes::CreateNote < Notebook::BaseAction
  post "/notes"

  call do
    input = validate(CreateNoteContract)
    note = Note.new(NOTES.size.to_i64 + 1, input.title, input.body)
    NOTES << note
    render status_code: 201
  end
end
```

```crystal [src/actions/notes/create_note.jbuilder]
json.partial! "notes/partials/note", note: note
```

```crystal [src/actions/notes/partials/note.jbuilder]
# locals: note
json.id note.id
json.title note.title
json.body note.body
```

Listing notes needs no input, so it has no contract:

```crystal [src/actions/notes/list_notes.cr]
class Notes::ListNotes < Notebook::BaseAction
  get "/notes"

  call do
    notes = NOTES
    render
  end
end
```

```crystal [src/actions/notes/list_notes.jbuilder]
json.array!("notes", notes) do |json, note|
  json.id note.id
  json.title note.title
end
```

Fetching one by ID — the contract says what identifies a note in the URL:

```crystal [src/actions/notes/show_note_contract.cr]
class Notes::ShowNoteContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

```crystal [src/actions/notes/show_note.cr]
class Notes::ShowNote < Notebook::BaseAction
  get "/notes/:id"

  call do
    input = validate(ShowNoteContract)
    if note = NOTES.find { |candidate| candidate.id == input.id }
      render
    else
      render_json({error: "not_found"}, status_code: 404)
    end
  end
end
```

```crystal [src/actions/notes/show_note.jbuilder]
json.partial! "notes/partials/note", note: note
```

A few things to notice:

- Each endpoint is a class. `post "/notes"` and `get "/notes/:id"` register its routes.
- `validate(CreateNoteContract)` checks the request against the contract and returns typed input. If the request doesn't fit, Runcobo responds with an error and the rest of `call` doesn't run.
- After that line, `input.title` is a `String` and `input.body` is a `String?` — the types come from the contract.
- `render` renders the `.jbuilder` template with the action's name, beside it, using the local variables of `call`. Templates shared by an area's actions go in its `partials/`.

## 3. Run it

```sh
bin/cobo dev
```

```text
... INFO - runcobo: Runcobo 3.6.0 (development) is listening on http://localhost:3000
```

`cobo dev` watches `src/`, rebuilds on every save and restarts the server — and if a change doesn't compile, the previous version keeps running. See [`cobo dev`](/cli/#cobo-dev).

## 4. Try it

Create a note:

```sh
curl -i localhost:3000/notes \
  -H 'Content-Type: application/json' \
  -d '{"title":"Hello","body":"First note"}'
```

```http
HTTP/1.1 201 Created
X-Request-Id: 3f0c2d1e-...
Content-Type: application/json

{"id":1,"title":"Hello","body":"First note"}
```

List and fetch:

```sh
curl localhost:3000/notes
# {"notes":[{"id":1,"title":"Hello"}]}

curl localhost:3000/notes/1
# {"id":1,"title":"Hello","body":"First note"}
```

## 5. Send something invalid

```sh
curl -i localhost:3000/notes \
  -H 'Content-Type: application/json' \
  -d '{"title":""}'
```

```http
HTTP/1.1 422 Unprocessable Entity
Content-Type: application/json

{"errors":[{"source":"request","path":["title"],"code":"filled","params":{}}]}
```

The rest of `call` never ran: `validate` rejected the request, and Runcobo answered with a structured error that a client can map to a form field. Try a few more:

| Request | Status | Error code |
| --- | --- | --- |
| `GET /notes/abc` | 422 | `invalid_type` on `["id"]` — the path parameter isn't a number |
| `{"title": 42}` | 422 | `invalid_type` — a JSON number is not converted to a string |
| `{}` | 422 | `missing` on `["title"]` |
| body `{oops` | 400 | `invalid_json` |
| a body sent as `text/plain` | 415 | `unsupported_media_type` |

For the last row, change the header in the command above to `-H 'Content-Type: text/plain'`. Leaving the header out doesn't give a `415`: `curl -d` then sends `application/x-www-form-urlencoded`, which is read as a form.

## Where to go next

- See how a full application is organized: [Project Structure](/guide/project-structure)
- Store data in PostgreSQL, MySQL or SQLite: [Database Access](/guide/database)
- Learn everything an action can do: [Actions](/guide/actions)
- Go deeper on validation: [Request Contracts](/guide/contracts)
- Read a complete application: [Example: A Complete Blog](/guide/example)
