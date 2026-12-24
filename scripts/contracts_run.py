"""Runs the complete examples of the Contracts page, from the page, on the released Runcobo."""
import re, os, shutil, subprocess
import docs_run as d
STUB = '''require "set"
# Stands in for the queries an application writes.
class FakeStore
  record Product, name : String, price : Int32
  record Row, id : Int64
  record User, id : Int64, name : String, bio : String?
  PRODUCTS = [Product.new("Green tea", 12), Product.new("Tea kettle", 60)]
  class_property user = User.new(1_i64, "Ada", "Hi")
  def search_products(*, q : String?, min_price : Int32?, max_price : Int32?, sort : String, row_limit : Int32, row_offset : Int64)
    PRODUCTS.select { |p| (q.nil? || p.name.downcase.includes?(q.downcase)) && (max_price.nil? || p.price <= max_price) && (min_price.nil? || p.price >= min_price) }
  end
  def transaction(&)
    result = yield self
    result.as(typeof(result) | Nil)
  end
  def create_order(*, email : String); Row.new(1_i64); end
  def create_order_line(*, order_id : Int64, product_id : Int64, quantity : Int32); end
  def update_user?(*, id : Int64, name : String?, name_present : Bool, bio : String?, bio_present : Bool) : User?
    return unless id == 1
    old = FakeStore.user
    FakeStore.user = User.new(old.id, name_present ? name.not_nil! : old.name, bio_present ? bio : old.bio)
  end
  def create_booking(*, check_in : Time, check_out : Time); Row.new(1_i64); end
end
'''
def main():
    shutil.rmtree(d.WORK, ignore_errors=True); os.makedirs(d.WORK)
    q = d.Page("quick-start"); root = d.WORK + "/shop"
    d.sh("crystal init app shop", d.WORK); d.add_dependency(root, q.get(1, "shard.yml"))
    r = d.sh("shards install", root); d.check("released runcobo installs", r.returncode == 0)
    d.log("DOCRUN NOTE " + next((l for l in r.stdout.split("\n") if "Installing runcobo" in l), "?"))
    d.check("cobo init", d.sh("bin/cobo init --database none", root).returncode == 0)
    blocks = d.Page("contracts").steps["Complete examples"]
    d.write(root, "src/fake_store.cr", STUB)
    base = d.read(root, "src/actions/base_action.cr")
    d.write(root, "src/actions/base_action.cr", 'require "../fake_store"\n' + d.into_class(base.replace("\nend", "\n  # store\nend"), "protected def store : FakeStore\n  FakeStore.new\nend\n"))
    for lang, path, code in blocks:
        if path.startswith("src/contracts/"): d.write(root, path, code)
        elif path.startswith("src/actions/"):
            name = os.path.basename(path)[:-3].capitalize()
            d.write(root, path, f"abstract class {name} < Shop::BaseAction\n" + "".join("  " + l if l.strip() else l for l in code.splitlines(True)) + "end\n")
    dev = d.Dev(root); ok, out = dev.wait("all examples"); d.check("the examples compile", ok, out[-1500:])
    if ok:
        for lang, _, code in blocks:
            if lang != "sh": continue
            for part in code.strip().split("\n\n"):
                lines = part.split("\n")
                cmd = "\n".join(l for l in lines if not l.startswith("#")); want = "".join(l[1:].strip() for l in lines if l.startswith("#"))
                st, _, body = d.curl(cmd.replace("curl ", "", 1)); d.check("curl " + cmd[5:].replace("\n", " ")[:150], body.strip() == want, f"{st} got {body} want {want}")
                d.log("DOCRUN NOTE status %d" % st)
        for data in ['{"check_in":"2027-1-3","check_out":"soon"}', '{"check_in":"2027-01-30x","check_out":"2027-13-01"}']:
            st, _, body = d.curl(f"{d.BASE}/bookings {d.JSONH} -d '{data}'"); d.check("bad dates " + data, st == 422 and body.count("invalid_date") == 2, body)
        st, _, body = d.curl(f"-X PATCH {d.BASE}/users/9 {d.JSONH} -d '{{\"name\":\"x\"}}'"); d.check("missing user", st == 404, body)
    dev.stop()
    d.sh("crystal tool format --check src/contracts src/actions", root)
    bad = [n for ok, n, _ in d.results if not ok]
    d.log("DOCRUN SUMMARY %d passed, %d failed" % (len(d.results) - len(bad), len(bad))); raise SystemExit(bool(bad))
main()
