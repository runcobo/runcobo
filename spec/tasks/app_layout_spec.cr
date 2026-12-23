require "./spec_helper"

# Applications laid out as `cobo init` and the guide do, compiled for real.
module AppLayoutSpec
  ARCHIVE = <<-CRYSTAL
    class Posts::ArchivePost < Posts
      get "/posts/:id/archive"

      call do
        render_plain "archived \#{response.headers["X-Mark"]?}"
      end
    end
    CRYSTAL

  def self.write(root : Path, path : String, content : String) : Nil
    Dir.mkdir_p((root / path).parent)
    File.write(root / path, content)
  end

  def self.libraries(root : Path) : Nil
    Dir.mkdir_p(root / "lib")
    Dir.glob((TaskSpec::ROOT / "lib/*").to_s).each do |dependency|
      File.symlink(dependency, root / "lib" / Path[dependency].basename)
    end
    File.symlink(TaskSpec::ROOT, root / "lib/runcobo")
  end

  def self.project(&)
    Runcobo::Tasks.temporary_directory("app-layout-") do |root|
      libraries(root)
      write(root, "src/app.cr", <<-CRYSTAL)
        require "runcobo"
        require "./actions/**"
        require "./contracts/**"
        CRYSTAL
      write(root, "src/main.cr", <<-CRYSTAL)
        require "./app"

        ARGV.each do |path|
          io = IO::Memory.new
          response = HTTP::Server::Response.new(io)
          Runcobo::RouteHandler.new.call(HTTP::Server::Context.new(HTTP::Request.new("GET", path), response))
          response.close
          puts HTTP::Client::Response.from_io(io.rewind).body
        end
        CRYSTAL
      write(root, "src/actions/posts.cr", <<-CRYSTAL)
        abstract class Posts < BaseAction
          before mark

          get "/posts/:id", :show_post do
            input = validate(ShowPostContract)
            render
          end

          private def mark
            response.headers["X-Mark"] = "yes"
          end
        end
        CRYSTAL
      write(root, "src/actions/comments/show_comment.cr", <<-CRYSTAL)
        class Comments::ShowComment < BaseAction
          get "/comments/:id"

          call do
            input = validate(ShowCommentContract)
            render_plain "comment \#{input.id}"
          end
        end
        CRYSTAL
      write(root, "src/contracts/posts/show_post_contract.cr", <<-CRYSTAL)
        class Posts::ShowPostContract < RequestValidation::Contract
          schema do
            required :id, Int64
          end
        end
        CRYSTAL
      write(root, "src/contracts/comments/show_comment_contract.cr", <<-CRYSTAL)
        class Comments::ShowCommentContract < RequestValidation::Contract
          schema do
            required :id, Int64
          end
        end
        CRYSTAL
      write(root, "src/views/posts/show_post.jbuilder", "json.id input.id\n")
      yield root
    end
  end

  def self.crystal(root : Path, args : Array(String)) : Runcobo::Tasks::Result
    Runcobo::Tasks::Runner.new.run("crystal", args, chdir: root, capture: true, check: false)
  end
end

describe "application layout" do
  it "loads a group, an action in a file of its own, contracts and templates from their folders" do
    AppLayoutSpec.project do |root|
      AppLayoutSpec.write(root, "src/actions/posts/archive_post.cr", AppLayoutSpec::ARCHIVE)
      result = AppLayoutSpec.crystal(root, ["run", "src/main.cr", "--", "/posts/7", "/posts/7/archive", "/comments/8"])
      result.exit_code.should eq(0), result.output + result.error
      result.output.should eq(%({"id":7}\narchived yes\ncomment 8\n))
    end
  end

  it "loads a group from inside its area's folder only while nothing there loads before it" do
    AppLayoutSpec.project do |root|
      Dir.mkdir(root / "src/actions/posts")
      File.rename(root / "src/actions/posts.cr", root / "src/actions/posts/posts.cr")
      alone = AppLayoutSpec.crystal(root, ["build", "--no-codegen", "--no-color", "src/main.cr"])
      alone.exit_code.should eq(0), alone.output + alone.error

      AppLayoutSpec.write(root, "src/actions/posts/archive_post.cr", AppLayoutSpec::ARCHIVE.sub("< Posts", "< BaseAction"))
      sibling = AppLayoutSpec.crystal(root, ["build", "--no-codegen", "--no-color", "src/main.cr"])
      sibling.exit_code.should_not eq(0)
      (sibling.output + sibling.error).should contain("Posts is not a class, it's a module")
    end
  end

  it "compiles a project as cobo init writes it" do
    Runcobo::Tasks.temporary_directory("app-layout-") do |root|
      File.write(root / "shard.yml", "name: blog\nversion: 0.1.0\n\ndependencies:\n  runcobo:\n    github: runcobo/runcobo\n")
      Runcobo::Tasks::ProjectInit.new(root, "none", TaskSpec::FakeRunner.new, IO::Memory.new).run
      AppLayoutSpec.libraries(root)
      result = AppLayoutSpec.crystal(root, ["build", "--no-codegen", "--no-color", "src/main.cr"])
      result.exit_code.should eq(0), result.output + result.error
    end
  end
end
