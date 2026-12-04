require "./spec_helper"

describe "POST /posts/:post_id/comments" do
  it "adds a comment without the admin token" do
    post = TEST_STORE.create_post(title: "Hello", body: "World")

    response = dispatch("POST", "/posts/#{post.id}/comments", %({"author":"Ada","body":"Nice"}), json_headers)

    response.status_code.should eq(201)
    json(response)["post_id"].as_i64.should eq(post.id)
  end

  it "answers 404 when the post doesn't exist" do
    response = dispatch("POST", "/posts/999/comments", %({"author":"Ada","body":"Nice"}), json_headers)
    response.status_code.should eq(404)
  end
end
