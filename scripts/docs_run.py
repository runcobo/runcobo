"""Follows the Quick Start and the tutorial, taking every file and command from the pages."""
import glob, json, os, re, shutil, signal, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = "/tmp/docs-run"
BASE = "http://localhost:3000"
results = []

def log(*a): print(*a, flush=True)
def check(name, ok, detail=""):
    results.append((bool(ok), name, detail))
    log(("DOCRUN PASS " if ok else "DOCRUN FAIL ") + name + ("" if ok or not detail else " :: " + str(detail)[:600].replace("\n", " | ")))
def sh(cmd, cwd=None, env=None, timeout=900):
    log(f"$ {cmd}")
    t = time.time()
    r = subprocess.run(["bash", "-c", cmd], cwd=cwd, env={**os.environ, **(env or {})}, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, text=True, timeout=timeout)
    log(r.stdout.rstrip()[-5000:]); log(f"[exit {r.returncode}, {time.time()-t:.0f}s]")
    return r
def write(root, path, text):
    p = os.path.join(root, path); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w").write(text)
def read(root, path): return open(os.path.join(root, path)).read()

class Page:
    """Titled code blocks, by step number."""
    def __init__(self, name):
        self.steps = {}
        text = open(f"{ROOT}/website/guide/{name}.md").read()
        for part in re.split(r"^## ", text, flags=re.M)[1:]:
            head = part.split("\n", 1)[0]
            m = re.match(r"(\d+)\.", head)
            key = int(m[1]) if m else head
            self.steps[key] = [(l, t, c) for l, t, c in re.findall(r"^```(\w+)[^\n\[]*(?:\[([^\]]+)\])?[^\n]*\n(.*?)^```", part, re.S | re.M)]
    def get(self, step, title, nth=0): return [c for _, t, c in self.steps[step] if t == title][nth]
    def text(self, step, needle): return next(c for _, _, c in self.steps[step] if needle in c)

class Dev:
    def __init__(self, root, env=None):
        self.path = root + ".dev.log"; self.f = open(self.path, "w")
        self.p = subprocess.Popen(["bin/cobo", "dev"], cwd=root, env={**os.environ, **(env or {})}, stdout=self.f,
                                  stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)
        self.mark = 0
    def out(self): return open(self.path).read()
    def sync(self): self.mark = len(self.out())
    def wait(self, label):
        """Waits for the build started since the last sync; returns (built, output)."""
        end = time.time() + 300
        while time.time() < end:
            new = self.out()[self.mark:]
            if "Build failed" in new: time.sleep(1); break
            if "cobo: Built in" in new or "reusing it" in new:
                time.sleep(2.5)
                new = self.out()[self.mark:]
                if new.count("changed; rebuilding") > new.count("cobo: Built in") + new.count("Build failed"): time.sleep(0.5); continue
                for _ in range(40):
                    if subprocess.run(["curl", "-sf", BASE + "/healthcheck"], stdout=subprocess.DEVNULL).returncode == 0: break
                    time.sleep(0.5)
                break
            if self.p.poll() is not None: break
            time.sleep(0.3)
        new = self.out()[self.mark:]; self.mark = len(self.out())
        log(f"--- cobo dev after: {label}\n{new.rstrip()[-3500:]}\n---")
        return "cobo: Built in" in new or "reusing it" in new, new
    def stop(self):
        self.p.send_signal(signal.SIGTERM)
        try: self.p.wait(20)
        except subprocess.TimeoutExpired: os.killpg(self.p.pid, signal.SIGKILL)

def save(dev, root, label, files, expect=True):
    dev.sync()
    for path, text in files.items():
        if text is None: os.remove(os.path.join(root, path))
        else: write(root, path, text)
    ok, out = dev.wait(label)
    if expect is None: log(f"DOCRUN NOTE {label}: {'builds' if ok else 'does not build (in between saves)'}")
    else: check(f"{label}: {'builds' if expect else 'stops the build'}", ok == expect, out[-600:])
    return out
def curl(args):
    r = subprocess.run(["bash", "-c", "curl -s -i " + args], stdout=subprocess.PIPE, text=True)
    head, _, body = r.stdout.replace("\r", "").partition("\n\n")
    status = int((head.split() + ["0", "0"])[1])
    log(f"$ curl {args}\n{head}\n\n{body}")
    return status, head, body
def into_class(source, code, top=False):
    code = "".join(("  " + l if l.strip() else l) for l in code.splitlines(True))
    if top:
        first, rest = source.split("\n", 1); return first + "\n" + code + "\n" + rest
    return re.sub(r"\nend\s*\Z", "\n\n" + code + "end\n", source)
def add_dependency(root, block):
    s = read(root, "shard.yml"); write(root, "shard.yml", s.rstrip() + "\n\n" + block)

JSONH = "-H 'Content-Type: application/json'"

def quick_start():
    q = Page("quick-start"); root = WORK + "/notebook"
    check("QS1 crystal init", sh("crystal init app notebook", WORK).returncode == 0)
    add_dependency(root, q.get(1, "shard.yml")); log(read(root, "shard.yml"))
    r = sh("shards install", root); check("QS1 shards install", r.returncode == 0 and os.path.exists(root + "/bin/cobo"))
    check("QS1 cobo init --database none", sh("bin/cobo init --database none", root).returncode == 0)
    log(read(root, "src/app.cr"))
    dev = Dev(root); ok, _ = dev.wait("first start"); check("QS1 cobo dev builds", ok)
    st, _, body = curl(f"{BASE}/ | head -c 1500"); check("QS1 welcome page", st == 200 and "Runcobo" in body)

    save(dev, root, "QS2 notes.cr", {"src/actions/notes.cr": q.get(2, "src/actions/notes.cr")})
    st, _, body = curl(f"{BASE}/notes"); check("QS2 GET /notes", body.strip() == '{"notes":["Buy milk","Call Ada"]}', body)

    path = "src/contracts/notes/create_note_contract.cr"
    save(dev, root, "QS3 contract saved first", {path: q.get(3, path)}, None)
    save(dev, root, "QS3 notes.cr", {"src/actions/notes.cr": q.get(3, "src/actions/notes.cr")})
    st, _, body = curl(f"{BASE}/notes {JSONH} -d '{{\"title\":\"Buy milk\"}}'")
    check("QS3 POST /notes", st == 201 and body.strip() == '{"id":1,"title":"Buy milk"}', (st, body))
    st, head, body = curl(f"{BASE}/notes {JSONH} -d '{{\"title\":\"\"}}'")
    want = q.text(3, "HTTP/1.1 422").split("\n\n")
    check("QS3 422 body", body.strip() == want[1].strip(), body)
    for line in want[0].strip().split("\n"): check(f"QS3 422 header '{line}'", line in head.split("\n"), head)
    for data, header, status, code in [("{}", None, 422, "missing"), ('{"title": 42}', None, 422, "invalid_type"),
                                       ("{oops", None, 400, "invalid_json"), ('{"title":"x"}', "text/plain", 415, "unsupported_media_type")]:
        st, _, body = curl(f"{BASE}/notes -H 'Content-Type: {header or 'application/json'}' -d '{data}'")
        check(f"QS3 table {data} {header or ''}", st == status and f'"code":"{code}"' in body and (status != 422 or '"path":["title"]' in body), (st, body))

    tpl = "src/views/notes/create_note.jbuilder"
    save(dev, root, "QS4 template saved first", {tpl: q.get(4, tpl)}, None)
    notes = read(root, "src/actions/notes.cr")
    line = "    render_json({id: note.id, title: note.title}, status_code: 201)\n"; assert line in notes
    notes = notes.replace(line, "    render status_code: 201\n")
    save(dev, root, "QS4 render", {"src/actions/notes.cr": notes})
    st, _, body = curl(f"{BASE}/notes {JSONH} -d '{{\"title\":\"Buy milk\"}}'")
    check("QS4 POST /notes through the template", st == 201 and body.strip() == '{"id":1,"title":"Buy milk","body":null}', (st, body))

    dev.sync(); os.rename(f"{root}/{tpl}", f"{root}/src/views/notes/create.jbuilder"); ok, out = dev.wait("QS5 rename")
    check("QS5 rename stops the build", not ok)
    check("QS5 text 'Template not found'", q.text(5, "Template not found").strip() in out, out)
    check("QS5 text 'previous server'", q.text(5, "previous server").strip() in out, out)
    st, _, body = curl(f"{BASE}/notes"); check("QS5 the API still answers", st == 200, st)
    dev.sync(); os.rename(f"{root}/src/views/notes/create.jbuilder", f"{root}/{tpl}"); ok, _ = dev.wait("QS5 rename back"); check("QS5 rename back builds", ok)
    out = save(dev, root, "QS5 note.titel", {tpl: q.get(4, tpl).replace("note.title", "note.titel")}, False)
    check("QS5 typo is named in the error", "titel" in out, out)
    save(dev, root, "QS5 typo fixed", {tpl: q.get(4, tpl)})

    path = "src/contracts/notes/show_note_contract.cr"
    save(dev, root, "QS6 contract", {path: q.get(6, path)}, None)
    notes = into_class(notes, q.get(6, "src/actions/notes.cr")); log(notes)
    save(dev, root, "QS6 endpoint before its template", {"src/actions/notes.cr": notes}, None)
    one = q.get(6, "src/views/notes/show_note.jbuilder"); part = "src/views/notes/partials/note.jbuilder"
    save(dev, root, "QS6 partial and templates", {part: q.get(6, part), tpl: one, "src/views/notes/show_note.jbuilder": one})
    curl(f"{BASE}/notes {JSONH} -d '{{\"title\":\"Buy milk\"}}'")
    lines = q.text(6, "localhost:3000/notes/1").strip().split("\n")
    for cmd, want in zip(lines[::2], lines[1::2]):
        st, _, body = curl(cmd.replace("curl ", "")); check(f"QS6 {cmd}", body.strip() == want[2:], (st, body))

    write(root, "spec/notes_spec.cr", q.get(7, "spec/notes_spec.cr"))
    r = sh("bin/cobo test", root); check("QS7 cobo test", r.returncode == 0 and "0 failures" in r.stdout and "2 examples" in r.stdout)
    dev.stop()
    return root

def partial_probe(root):
    """Does json.partial! work when the default engine is not Jbuilder?"""
    line = Page("views").text("Change the defaults", "Runcobo.views")
    for name, setup in [("water", 'Runcobo.views "src/views", engine: :water\n'), ("ecr", 'Runcobo.views "src/views", engine: :ecr\n'),
                        ("water, as the page says", line), ("ecr, as the page says", line.replace(":water", ":ecr"))]:
        copy = f"{WORK}/probe-{name.replace(', ', '-').replace(' ', '-')}"; shutil.copytree(root, copy, symlinks=True)
        write(copy, "src/app.cr", read(copy, "src/app.cr").replace('require "runcobo"\n', 'require "runcobo"\n\n' + setup, 1))
        n = read(copy, "src/actions/notes.cr").replace("render status_code: 201", "render status_code: 201, engine: :jbuilder")
        n = re.sub(r"^(\s+)render$", r"\1render engine: :jbuilder", n, flags=re.M); write(copy, "src/actions/notes.cr", n)
        r = sh("crystal build --no-codegen --no-color src/main.cr", copy)
        if "page" in name: check(f"views.md {name}", r.returncode == 0, r.stdout)
        else: log(f"DOCRUN NOTE partial probe, default engine {name}: {'builds' if r.returncode == 0 else 'FAILS'}")

def tutorial():
    t = Page("example"); root = WORK + "/blog"; H = "-H 'Authorization: Bearer secret'"
    sh("crystal init app blog", WORK); add_dependency(root, t.get(1, "shard.yml"))
    check("T1 shards install", sh("shards install", root).returncode == 0)
    check("T1 cobo init", sh("bin/cobo init", root).returncode == 0); log(read(root, "src/app.cr"))
    dev = Dev(root); ok, out = dev.wait("T1 first start"); check("T1 cobo dev", ok, out)
    st, _, body = curl(f"{BASE}/ | head -c 800"); check("T1 welcome page", st == 200)
    def migration(name, step, title):
        check(f"T{step} db new {name}", sh(f"bin/cobo db new {name}", root).returncode == 0)
        f = glob.glob(f"{root}/db/migrations/*_{name}.sql")[0]; open(f, "w").write(t.get(step, title))
        check(f"T{step} db migrate", sh("bin/cobo db migrate", root).returncode == 0)
    def queries(name, text, step):
        p = f"db/queries/{name}.sql"; old = read(root, p) + "\n" if os.path.exists(f"{root}/{p}") else ""
        write(root, p, old + text); dev.sync(); check(f"T{step} generate", sh("bin/cobo generate", root).returncode == 0)
        ok, out = dev.wait(f"T{step} generate"); check(f"T{step} builds after generate", ok, out[-600:])
    migration("create_posts", 2, "db/migrations/20261204093012_create_posts.sql")
    queries("posts", t.get(3, "db/queries/posts.sql"), 3)
    A, B, C = "src/actions/posts.cr", "src/actions/base_action.cr", "src/contracts/"
    files = {p: t.get(4, p) for p in [C + "posts/create_post_contract.cr", C + "posts/show_post_contract.cr", B, A,
             "src/views/posts/partials/post.jbuilder", "src/views/posts/create_post.jbuilder", "src/views/posts/show_post.jbuilder"]}
    save(dev, root, "T4", files)
    st, _, body = curl(f"""{BASE}/posts {JSONH} -d '{{"title":"Hello","body":"My first post"}}'"""); check("T4 create", st == 201, body)
    for p, want in [("1", 200), ("abc", 422), ("999", 404)]:
        st, _, body = curl(f"{BASE}/posts/{p}"); check(f"T4 GET /posts/{p}", st == want, (st, body))
    st, _, body = curl(f"""{BASE}/posts {JSONH} -d '{{"title":"   ","body":"x"}}'"""); check("T4 a title of spaces is refused", st == 422, (st, body))
    inner = re.search(r"BaseAction\n(.*)^end", t.get(4, B), re.S | re.M)[1].rstrip() + "\n"
    base = t.get(5, B).replace("  # ... store and not_found, as before\n", inner); check("T5 page has the placeholder line", inner in base)
    posts = t.get(4, A).replace('post "/posts", :create_post do', t.get(5, A).strip())
    save(dev, root, "T5", {B: base, A: posts}); dev.stop()
    dev = Dev(root, {"BLOG_ADMIN_TOKEN": "secret"}); ok, out = dev.wait("T5 restart with a token"); check("T5 restart", ok, out)
    st, _, body = curl(f"""{BASE}/posts {H} {JSONH} -d '{{"title":"Hello again","body":"From the admin"}}'"""); check("T5 with the token", st == 201, body)
    st, _, body = curl(f"""{BASE}/posts {JSONH} -d '{{"title":"Hello again","body":"x"}}'"""); check("T5 without it", st == 401, body)
    migration("create_comments", 6, "db/migrations/20261204093547_create_comments.sql")
    queries("comments", t.get(6, "db/queries/comments.sql"), 6)
    posts = re.sub(r"(if post = store.get_post\?.*?\n)(\s+)render\n", lambda m: m[1] + m[2] + t.get(6, A).strip() + "\n" + m[2] + "render\n", posts, flags=re.S)
    log(posts)
    save(dev, root, "T6", {**{p: t.get(6, p) for p in [C + "comments/create_comment_contract.cr", "src/actions/comments.cr", "src/views/comments/partials/comment.jbuilder",
         "src/views/comments/create_comment.jbuilder", "src/views/posts/show_post.jbuilder"]}, A: posts})
    st, _, body = curl(f"""{BASE}/posts/1/comments {JSONH} -d '{{"author":"Ada","body":"Nice post"}}'"""); check("T6 comment", st == 201, body)
    st, _, body = curl(f"{BASE}/posts/1"); check("T6 post shows it", st == 200 and "Nice post" in body, body)
    st, _, body = curl(f"""{BASE}/posts/999/comments {JSONH} -d '{{"author":"Ada","body":"x"}}'"""); check("T6 comment on a missing post", st == 404, body)
    queries("comments", t.get(7, "db/queries/comments.sql"), 7)
    posts = into_class(posts, t.get(7, A), top=True)
    save(dev, root, "T7", {A: posts, C + "posts/list_posts_contract.cr": t.get(7, C + "posts/list_posts_contract.cr"), "src/views/posts/list_posts.jbuilder": t.get(7, "src/views/posts/list_posts.jbuilder")})
    st, _, body = curl(f"'{BASE}/posts?per_page=1'"); check("T7 one per page", st == 200 and len(json.loads(body)["posts"]) == 1, body)
    st, _, body = curl(f"'{BASE}/posts?per_page=500'"); check("T7 per_page=500", st == 422, body)
    queries("posts", t.get(8, "db/queries/posts.sql"), 8)
    posts = into_class(posts, t.get(8, A))
    save(dev, root, "T8", {A: posts, **{p: t.get(8, p) for p in [C + "posts/update_post_contract.cr", C + "posts/delete_post_contract.cr", "src/views/posts/update_post.jbuilder"]}})
    st, _, body = curl(f"""-X PATCH {BASE}/posts/2 {H} {JSONH} -d '{{"title":"Changed"}}'"""); check("T8 patch keeps the body", st == 200 and '"title":"Changed"' in body and "From the admin" in body, body)
    st, _, _ = curl(f"-X DELETE {BASE}/posts/2 {H}"); check("T8 delete", st == 204, st)
    st, _, _ = curl(f"-X DELETE {BASE}/posts/2 {H}"); check("T8 delete again", st == 404, st)
    queries("posts", t.get(9, "db/queries/posts.sql"), 9)
    save(dev, root, "T9", {p: t.get(9, p) for p in ["src/actions/home.cr", "src/views/home/show_home.water", "src/views/layouts/application.water", "config/locales/app.en.yml"]})
    curl(f"""{BASE}/posts {H} {JSONH} -d '{{"title":"<script>alert(1)</script>","body":"x"}}'""")
    st, _, body = curl(f"{BASE}/"); check("T9 home page", st == 200 and "1 comment" in body and "&lt;script&gt;" in body and "<script>alert" not in body, body)
    H2 = "spec/spec_helper.cr"
    write(root, H2, read(root, H2) + "\n" + t.get(10, H2))
    write(root, "spec/posts_spec.cr", t.get(10, "spec/posts_spec.cr") + "\n" + t.get(10, "spec/posts_spec.cr", 1))
    r = sh("bin/cobo test --prepare", root); check("T10 cobo test --prepare", r.returncode == 0 and "0 failures, 0 errors" in r.stdout)
    last = "One more thing: sample data"
    write(root, "runcobo.yml", read(root, "runcobo.yml").rstrip() + "\n" + t.get(last, "runcobo.yml")); write(root, "src/seed.cr", t.get(last, "src/seed.cr"))
    check("T+ db seed", sh("bin/cobo db seed", root).returncode == 0)
    dev.stop()
    sh("psql -h 127.0.0.1 -U postgres -c 'DROP DATABASE blog_development WITH (FORCE)'")
    dev = Dev(root, {"BLOG_ADMIN_TOKEN": "secret"}); ok, out = dev.wait("T+ new database")
    st, _, body = curl(f"{BASE}/posts"); check("T+ cobo dev seeds a new database", st == 200 and "Welcome to the blog" in body, body); dev.stop()

def main():
    shutil.rmtree(WORK, ignore_errors=True); os.makedirs(WORK)
    # As published: does ~> 3.7 resolve today?
    os.makedirs(WORK + "/resolve"); write(WORK + "/resolve", "shard.yml", "name: x\nversion: 0.1.0\n\n" + Page("quick-start").get(1, "shard.yml"))
    r = sh("shards install --skip-postinstall --skip-executables", WORK + "/resolve")
    log(f"DOCRUN NOTE runcobo ~> 3.7 from GitHub today: {'resolves' if r.returncode == 0 else 'does not resolve'}")
    # Stand-in for the missing tag: this branch's framework code, served as v3.7.0.
    sh(f"mkdir -p {WORK}/runcobo && git archive HEAD | tar x -C {WORK}/runcobo && cd {WORK}/runcobo && git init -q && git add -A && git -c user.name=t -c user.email=t@example.com commit -qm x && git tag v3.7.0", ROOT)
    sh(f"git config --global url.file://{WORK}/runcobo.insteadOf https://github.com/runcobo/runcobo.git; rm -rf ~/.cache/shards ~/.shards")
    for name, step in [("quick start", lambda: partial_probe(quick_start())), ("tutorial", tutorial)]:
        try: step()
        except Exception as e:
            import traceback; traceback.print_exc(file=sys.stdout); check(f"{name} finished", False, repr(e))
        subprocess.run("pkill -f 'cobo dev'; pkill -f .local/runcobo/dev/server", shell=True); time.sleep(1)
    log("DOCRUN SUMMARY %d passed, %d failed" % (sum(r[0] for r in results), sum(not r[0] for r in results)))
    for ok, n, d in results:
        if not ok: log("  FAILED", n)
    sys.exit(any(not r[0] for r in results))
if __name__ == "__main__": main()
