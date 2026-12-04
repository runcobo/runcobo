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
end
