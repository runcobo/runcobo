require "./spec_helper"

private SECRET     = "a" * 32
private OLD_SECRET = "b" * 32

private def tamper(token : String, part : Int32) : String
  parts = token.split('.')
  bytes = Base64.decode(parts[part])
  bytes[0] ^= 1_u8
  parts[part] = Base64.urlsafe_encode(bytes, padding: false)
  parts.join('.')
end

private def token_expiring_at(time : Time) : String
  # A correctly signed payload with a chosen expiry.
  data = Base64.urlsafe_encode(%({"v":"42","p":"reset","e":#{time.to_unix}}), padding: false)
  key = OpenSSL::PKCS5.pbkdf2_hmac(SECRET, Runcobo::MessageVerifier::SALT, iterations: 1000, algorithm: OpenSSL::Algorithm::SHA256, key_size: 32)
  "#{data}.#{Base64.urlsafe_encode(OpenSSL::HMAC.digest(:sha256, key, data), padding: false)}"
end

describe Runcobo::MessageVerifier do
  verifier = Runcobo::MessageVerifier.new(SECRET)

  it "round-trips a value for its purpose" do
    token = verifier.generate("42", purpose: "reset", expires_in: 30.minutes)
    token.should match(/\A[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\z/)
    verifier.verify?(token, purpose: "reset").should eq("42")
    verifier.verify(token, purpose: "reset").should eq("42")
  end

  it "keeps the value readable but not changeable" do
    token = verifier.generate("42", purpose: "reset")
    String.new(Base64.decode(token.split('.')[0])).should contain(%("v":"42"))
    verifier.verify?(tamper(token, 0), purpose: "reset").should be_nil
    verifier.verify?(tamper(token, 1), purpose: "reset").should be_nil
  end

  it "rejects tokens for another purpose" do
    token = verifier.generate("42", purpose: "reset")
    verifier.verify?(token, purpose: "session").should be_nil
    expect_raises(Runcobo::InvalidMessage) { verifier.verify(token, purpose: "session") }
  end

  it "rejects expired tokens" do
    verifier.verify?(token_expiring_at(Time.utc + 1.minute), purpose: "reset").should eq("42")
    verifier.verify?(token_expiring_at(Time.utc - 1.second), purpose: "reset").should be_nil
  end

  it "keeps tokens without expires_in valid" do
    token = verifier.generate("", purpose: "reset")
    verifier.verify?(token, purpose: "reset").should eq("")
  end

  it "rejects tokens signed with another secret" do
    token = Runcobo::MessageVerifier.new(OLD_SECRET).generate("42", purpose: "reset")
    verifier.verify?(token, purpose: "reset").should be_nil
  end

  it "verifies tokens signed with an old secret and signs with the new one" do
    old_token = Runcobo::MessageVerifier.new(OLD_SECRET).generate("42", purpose: "reset")
    rotated = Runcobo::MessageVerifier.new(SECRET, old_secrets: [OLD_SECRET])
    rotated.verify?(old_token, purpose: "reset").should eq("42")
    verifier.verify?(rotated.generate("7", purpose: "reset"), purpose: "reset").should eq("7")
  end

  it "returns nil for malformed tokens" do
    ["", ".", "a.b.c", "not base64!.sig", "abc", "#{"x" * 10}.#{"y" * 43}"].each do |token|
      verifier.verify?(token, purpose: "reset").should be_nil
    end
  end

  it "does not verify an encrypted token" do
    token = Runcobo::MessageEncryptor.new(SECRET).encrypt("42", purpose: "reset")
    verifier.verify?(token, purpose: "reset").should be_nil
  end

  it "rejects short secrets, empty purposes and non-positive expiry" do
    expect_raises(ArgumentError, /at least 32 bytes/) { Runcobo::MessageVerifier.new("short") }
    expect_raises(ArgumentError, /at least 32 bytes/) { Runcobo::MessageVerifier.new(SECRET, old_secrets: ["short"]) }
    expect_raises(ArgumentError, /purpose/) { verifier.generate("42", purpose: "") }
    expect_raises(ArgumentError, /purpose/) { verifier.verify?("a.b", purpose: "") }
    expect_raises(ArgumentError, /expires_in/) { verifier.generate("42", purpose: "reset", expires_in: Time::Span.zero) }
  end
end

describe Runcobo::MessageEncryptor do
  encryptor = Runcobo::MessageEncryptor.new(SECRET)

  it "round-trips a value without exposing it" do
    token = encryptor.encrypt(%({"user_id":42}), purpose: "session", expires_in: 14.days)
    token.split('.').size.should eq(3)
    token.should_not contain("user_id")
    encryptor.decrypt?(token, purpose: "session").should eq(%({"user_id":42}))
    encryptor.decrypt(token, purpose: "session").should eq(%({"user_id":42}))
  end

  it "uses a fresh IV for every token" do
    encryptor.encrypt("42", purpose: "session").should_not eq(encryptor.encrypt("42", purpose: "session"))
  end

  it "rejects any change to the ciphertext, IV or tag" do
    token = encryptor.encrypt("42", purpose: "session")
    3.times { |part| encryptor.decrypt?(tamper(token, part), purpose: "session").should be_nil }
  end

  it "rejects tokens for another purpose or from another secret" do
    token = encryptor.encrypt("42", purpose: "session")
    encryptor.decrypt?(token, purpose: "reset").should be_nil
    Runcobo::MessageEncryptor.new(OLD_SECRET).decrypt?(token, purpose: "session").should be_nil
    expect_raises(Runcobo::InvalidMessage) { encryptor.decrypt(token, purpose: "reset") }
  end

  it "decrypts tokens made with an old secret" do
    old_token = Runcobo::MessageEncryptor.new(OLD_SECRET).encrypt("42", purpose: "session")
    Runcobo::MessageEncryptor.new(SECRET, old_secrets: [OLD_SECRET]).decrypt?(old_token, purpose: "session").should eq("42")
  end

  it "returns nil for malformed tokens" do
    ["", "..", "a.b", "a.b.c.d", "!!.!!.!!", "#{"A" * 8}.#{"A" * 4}.#{"A" * 22}"].each do |token|
      encryptor.decrypt?(token, purpose: "session").should be_nil
    end
  end

  it "does not decrypt a signed token" do
    token = Runcobo::MessageVerifier.new(SECRET).generate("42", purpose: "session")
    encryptor.decrypt?(token, purpose: "session").should be_nil
  end

  it "rejects short secrets and empty purposes" do
    expect_raises(ArgumentError, /at least 32 bytes/) { Runcobo::MessageEncryptor.new("short") }
    expect_raises(ArgumentError, /purpose/) { encryptor.encrypt("42", purpose: "") }
  end
end
