require "./spec_helper"

describe "GET /posts" do
  it "lists posts newest first, each with its comments" do
    first = TEST_STORE.create_post(title: "First", body: "One")
    second = TEST_STORE.create_post(title: "Second", body: "Two")
    TEST_STORE.create_comment?(post_id: first.id, author: "Ada", body: "Nice")

    response = dispatch("GET", "/posts")

    response.status_code.should eq(200)
    posts = json(response)["posts"].as_a
    posts.map(&.["title"].as_s).should eq(["Second", "First"])
    posts[1]["comments"][0]["author"].as_s.should eq("Ada")
    posts[0]["comments"].as_a.should be_empty
    json(response)["meta"]["total"].as_i.should eq(2)
  end

  it "loads the comments of a page with a fixed number of queries" do
    3.times { |i| TEST_STORE.create_comment?(post_id: TEST_STORE.create_post(title: "P#{i}", body: "b").id, author: "A", body: "c") }
    queries = [] of String
    store = TEST_STORE.with_observer(->(event : Blog::Store::QueryEvent) { queries << event.query_name; nil })

    dispatch("GET", "/posts", handler: Blog::RouteHandler.new(store)).status_code.should eq(200)

    queries.should eq(["ListPosts", "CountPosts", "ListCommentsForPosts"])
  end

  it "paginates" do
    3.times { |i| TEST_STORE.create_post(title: "Post #{i}", body: "b") }

    response = dispatch("GET", "/posts?page=2&per_page=2")

    json(response)["posts"].as_a.map(&.["title"].as_s).should eq(["Post 0"])
    json(response)["meta"]["page"].as_i.should eq(2)
  end

  it "answers an empty page for a page number past the end" do
    response = dispatch("GET", "/posts?page=2147483647&per_page=100")

    response.status_code.should eq(200)
    json(response)["posts"].as_a.should be_empty
  end

  it "rejects a page size over 100" do
    dispatch("GET", "/posts?per_page=500").status_code.should eq(422)
  end
end

describe "GET /posts/:id" do
  it "shows a post with its comments" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")
    TEST_STORE.create_comment?(post_id: post.id, author: "Ada", body: "Nice")

    response = dispatch("GET", "/posts/#{post.id}")

    response.status_code.should eq(200)
    json(response)["title"].as_s.should eq("Hello")
    json(response)["comments"].as_a.size.should eq(1)
  end

  it "answers 404 for a missing post" do
    response = dispatch("GET", "/posts/999")
    response.status_code.should eq(404)
    json(response)["error"].as_s.should eq("post_not_found")
  end
end

describe "POST /posts" do
  it "creates a post" do
    response = dispatch("POST", "/posts", %({"title":"  Hello  ","body":"World"}), admin_headers)

    response.status_code.should eq(201)
    json(response)["title"].as_s.should eq("Hello")
    TEST_STORE.count_posts.total.should eq(1)
  end

  it "requires the admin token" do
    dispatch("POST", "/posts", %({"title":"Hello","body":"World"}), json_headers).status_code.should eq(401)
    wrong = HTTP::Headers{"Content-Type" => "application/json", "Authorization" => "Bearer nope"}
    dispatch("POST", "/posts", %({"title":"Hello","body":"World"}), wrong).status_code.should eq(401)
    TEST_STORE.count_posts.total.should eq(0)
  end

  it "reports every invalid field" do
    response = dispatch("POST", "/posts", %({"title":""}), admin_headers)

    response.status_code.should eq(422)
    json(response)["errors"].as_a.map(&.["path"][0].as_s).sort.should eq(["body", "title"])
  end
end

describe "PATCH /posts/:id" do
  it "changes only the fields sent" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")

    response = dispatch("PATCH", "/posts/#{post.id}", %({"title":"Hi"}), admin_headers)

    response.status_code.should eq(200)
    TEST_STORE.get_post(id: post.id).title.should eq("Hi")
    TEST_STORE.get_post(id: post.id).body.should eq("World")
  end

  it "answers 404 for a missing post" do
    dispatch("PATCH", "/posts/999", %({"title":"Hi"}), admin_headers).status_code.should eq(404)
  end
end

describe "DELETE /posts/:id" do
  it "deletes a post and its comments" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")
    TEST_STORE.create_comment?(post_id: post.id, author: "Ada", body: "Nice")

    dispatch("DELETE", "/posts/#{post.id}", headers: admin_headers).status_code.should eq(204)

    TEST_STORE.get_post?(id: post.id).should be_nil
    TEST_STORE.list_comments_for_post(post_id: post.id).should be_empty
  end
end
