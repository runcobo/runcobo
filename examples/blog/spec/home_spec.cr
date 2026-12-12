require "./spec_helper"

describe "GET /" do
  it "lists posts with their comment counts, escaping their titles" do
    post = TEST_STORE.create_post(title: "<script>alert(1)</script>", body: "b")
    2.times { TEST_STORE.create_comment?(post_id: post.id, author: "A", body: "c") }

    response = dispatch("GET", "/")

    response.status_code.should eq(200)
    response.content_type.should eq("text/html")
    response.body.should contain("&lt;script&gt;alert(1)&lt;/script&gt;")
    response.body.should_not contain("<script>alert")
    response.body.should contain("2 comments")
  end

  it "speaks the reader's language" do
    post = TEST_STORE.create_post(title: "你好", body: "b")
    TEST_STORE.create_comment?(post_id: post.id, author: "A", body: "c")

    response = dispatch("GET", "/", headers: HTTP::Headers{"Accept-Language" => "zh-CN,zh;q=0.9,en;q=0.8"})

    response.headers["Content-Language"].should eq("zh-CN")
    response.headers["Vary"].should contain("Accept-Language")
    response.body.should contain(%(<html lang="zh-CN">))
    response.body.should contain("<h1>博客</h1>")
    response.body.should contain("1 条评论")
  end

  it "uses English for other languages" do
    response = dispatch("GET", "/", headers: HTTP::Headers{"Accept-Language" => "ja"})
    response.headers["Content-Language"].should eq("en")
    response.body.should contain("<h1>Blog</h1>")
  end
end
