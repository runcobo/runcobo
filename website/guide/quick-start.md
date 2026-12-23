---
description: Build a small JSON API with Runcobo, one step at a time. No database needed.
---

# Quick Start

You'll build a small notes API: list notes, add one, fetch one. Each step runs, so you can stop anywhere. Notes are kept in memory, so all you need is Crystal ([install it](https://crystal-lang.org/install/)).

## 1. Create the project

```sh
crystal init app notebook
cd notebook
```

Add Runcobo to `shard.yml`:

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.7
```

Install it, set the project up without a database, and start it:

```sh
shards install
bin/cobo init --database none
bin/cobo dev
```

Open [http://localhost:3000](http://localhost:3000). A welcome page means it works. Leave `cobo dev` running: it rebuilds each time you save.

## 2. Add an endpoint

Create a file for everything about notes:

```crystal [src/actions/notes.cr]
abstract class Notes < Notebook::BaseAction
  get "/notes", :list_notes do
    render_json({notes: ["Buy milk", "Call Ada"]})
  end
end
```

Save it, and in another terminal:

```sh
curl localhost:3000/notes
# {"notes":["Buy milk","Call Ada"]}
```

An endpoint is a route, a name and a block. There's nothing to register: `cobo init` wrote a `src/app.cr` that loads every file in `src/actions/`.

## 3. Accept input

To add notes, first say what a client may send. That's a **contract**, in a file of its own:

```crystal [src/contracts/notes/create_note_contract.cr]
class Notes::CreateNoteContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
    optional :body, String
  end
end
```

Then use it. Replace `notes.cr` with:

```crystal [src/actions/notes.cr]
abstract class Notes < Notebook::BaseAction
  record Note, id : Int64, title : String, body : String?
  NOTES = [] of Note   # in memory, so a restart clears it

  get "/notes", :list_notes do
    render_json({notes: NOTES.map(&.title)})
  end

  post "/notes", :create_note do
    input = validate(CreateNoteContract)
    note = Note.new(NOTES.size.to_i64 + 1, input.title, input.body)
    NOTES << note
    render_json({id: note.id, title: note.title}, status_code: 201)
  end
end
```

```sh
curl localhost:3000/notes -H 'Content-Type: application/json' -d '{"title":"Buy milk"}'
# {"id":1,"title":"Buy milk"}
```

Now send something wrong:

```sh
curl -i localhost:3000/notes -H 'Content-Type: application/json' -d '{"title":""}'
```

```http
HTTP/1.1 422 Unprocessable Entity
Content-Type: application/json

{"errors":[{"source":"request","path":["title"],"code":"filled","params":{}}]}
```

(Other headers are left out here.) You didn't write that response. `validate` found the problem, answered the client and stopped the block, so the lines below it only ever see good input. There, `input.title` is a `String` and `input.body` is a `String?`.

::: details Try a few more bad requests
| Send | You get |
| --- | --- |
| `{}` | `422`, `missing` on `title` |
| `{"title": 42}` | `422`, `invalid_type`: a JSON number isn't turned into a string |
| `{oops` | `400`, `invalid_json` |
| the header `Content-Type: text/plain` | `415`, `unsupported_media_type` |
:::

## 4. Move the JSON to a template

Building JSON in the action gets crowded as it grows. A **template** keeps it apart. Create one named after the endpoint:

```crystal [src/views/notes/create_note.jbuilder]
json.id note.id
json.title note.title
json.body note.body
```

and in `:create_note`, replace the `render_json` line with:

```crystal
render status_code: 201
```

`render` finds the template by the endpoint's name, and the template can use the block's local variables, such as `note`.

## 5. Break it

Rename `create_note.jbuilder` to `create.jbuilder` and look at `cobo dev`. The build stops with:

```text
Template not found: src/views/notes/create_note.jbuilder
```

```text
cobo: Build failed; the previous server keeps running
```

The mistake never reached a request, and the API still answers. Now rename the file back.

Any typo works the same way. Try `note.titel` in the template.

## 6. Fetch one note

`:id` in a route is an input like any other, so it goes in a contract:

```crystal [src/contracts/notes/show_note_contract.cr]
class Notes::ShowNoteContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

Add the endpoint to `Notes`:

```crystal [src/actions/notes.cr]
get "/notes/:id", :show_note do
  input = validate(ShowNoteContract)
  if note = NOTES.find { |candidate| candidate.id == input.id }
    render
  else
    render_json({error: "not_found"}, status_code: 404)
  end
end
```

`cobo dev` now asks for `show_note.jbuilder`, because this endpoint has no template yet. It returns the same fields as `:create_note`, so share them. Move the three lines into a **partial**, which names the variables it needs on its first line:

```crystal [src/views/notes/partials/note.jbuilder]
# locals: note
json.id note.id
json.title note.title
json.body note.body
```

Both templates are now one line, the same in `create_note.jbuilder` and `show_note.jbuilder`:

```crystal [src/views/notes/show_note.jbuilder]
json.partial! "notes/partials/note", note: note
```

The rebuild cleared the notes, so add one again, then:

```sh
curl localhost:3000/notes/1
# {"id":1,"title":"Buy milk","body":null}
curl localhost:3000/notes/9
# {"error":"not_found"}
curl localhost:3000/notes/abc
# {"errors":[{"source":"request","path":["id"],"code":"invalid_type","params":{"expected":"Int64"}}]}
```

## 7. Test it

`cobo init` wrote a helper, `dispatch`, that sends a request through the app without a server:

```crystal [spec/notes_spec.cr]
require "./spec_helper"

describe "POST /notes" do
  it "creates a note" do
    response = dispatch("POST", "/notes", %({"title":"Buy milk"}), json_headers)
    response.status_code.should eq(201)
  end

  it "refuses an empty title" do
    response = dispatch("POST", "/notes", %({"title":""}), json_headers)
    response.status_code.should eq(422)
  end
end
```

```sh
bin/cobo test
```

## What you've seen

`:create_note` in `Notes` gave you three things that find each other by name:

```tree
src/
  actions/
    notes.cr                       # the route and the logic
  contracts/
    notes/
      create_note_contract.cr      # what comes in
  views/
    notes/
      create_note.jbuilder         # what goes out
```

That's how every Runcobo app is laid out. From here:

- **Add a database.** [Tutorial: A Blog](/guide/example) builds a complete app on PostgreSQL.
- **Get Swagger UI.** [OpenAPI Documents](/guide/openapi) turns these files into API docs.
- **Look something up.** The [Cheat Sheet](/guide/cheatsheet) has everything on one page.
