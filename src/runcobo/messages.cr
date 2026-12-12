require "base64"
require "crypto/subtle"
require "json"
require "openssl"
require "openssl/hmac"

module Runcobo
  # Raised by `MessageVerifier#verify` and `MessageEncryptor#decrypt` for a
  # token that was tampered with, has expired, or was made for another purpose.
  class InvalidMessage < Exception
  end

  # :nodoc:
  module Messages
    MIN_SECRET_BYTES =   32
    KEY_ITERATIONS   = 1000

    def self.derive_keys(secret : String, old_secrets : Enumerable(String), salt : String) : Array(Bytes)
      ([secret] + old_secrets.to_a).map do |value|
        if value.bytesize < MIN_SECRET_BYTES
          raise ArgumentError.new("Message secrets must be at least #{MIN_SECRET_BYTES} bytes; generate one with Random::Secure.urlsafe_base64(48)")
        end
        OpenSSL::PKCS5.pbkdf2_hmac(value, salt, iterations: KEY_ITERATIONS, algorithm: OpenSSL::Algorithm::SHA256, key_size: 32)
      end
    end

    def self.payload(value : String, purpose : String, expires_in : Time::Span?) : String
      check_purpose(purpose)
      if expires_in && expires_in <= Time::Span.zero
        raise ArgumentError.new("expires_in must be positive")
      end
      JSON.build do |json|
        json.object do
          json.field "v", value
          json.field "p", purpose
          json.field "e", (Time.utc + expires_in).to_unix if expires_in
        end
      end
    end

    # The value in a verified or decrypted payload, if it was made for
    # `purpose` and hasn't expired.
    def self.open(payload : String, purpose : String) : String?
      check_purpose(purpose)
      data = JSON.parse(payload).as_h?
      return unless data
      return unless data["p"]?.try(&.as_s?) == purpose
      if expires = data["e"]?
        expires_at = expires.as_i64?
        return unless expires_at && Time.utc.to_unix < expires_at
      end
      data["v"]?.try(&.as_s?)
    rescue JSON::ParseException
      nil
    end

    def self.encode(bytes : Bytes | String) : String
      Base64.urlsafe_encode(bytes, padding: false)
    end

    def self.decode?(text : String) : Bytes?
      return unless text.matches?(/\A[A-Za-z0-9_-]*\z/)
      Base64.decode(text)
    rescue Base64::Error
      nil
    end

    def self.check_purpose(purpose : String) : Nil
      raise ArgumentError.new("purpose must not be empty") if purpose.empty?
    end
  end

  # Signs strings so they can be handed to a client and trusted when they come
  # back: the client can read the value but not change it. Use it for
  # password-reset links and signed download URLs. For cookies, use
  # `EncryptedCookie`.
  #
  # ```
  # RESET_LINKS = Runcobo::MessageVerifier.new(ENV["SESSION_SECRET"])
  #
  # token = RESET_LINKS.generate(user.id.to_s, purpose: "password_reset", expires_in: 30.minutes)
  # RESET_LINKS.verify?(token, purpose: "password_reset") # => "42", or nil
  # ```
  #
  # Every token is made for one `purpose`, and only verifies for that purpose.
  # Create a verifier once at startup: making one derives its keys.
  class MessageVerifier
    SALT = "runcobo message verifier"

    # `secret` signs new tokens; tokens signed with `secret` or any of
    # `old_secrets` still verify, so secrets can be rotated. Each secret must
    # be at least 32 bytes.
    def initialize(secret : String, *, old_secrets : Enumerable(String) = [] of String)
      @keys = Messages.derive_keys(secret, old_secrets, SALT)
    end

    # A signed token for `value`, valid for `purpose`, expiring after
    # `expires_in` (never, if `nil`).
    def generate(value : String, *, purpose : String, expires_in : Time::Span? = nil) : String
      data = Messages.encode(Messages.payload(value, purpose, expires_in))
      "#{data}.#{sign(data, @keys.first)}"
    end

    # The value in `token`, or `nil` if it was changed, has expired or was made
    # for another purpose.
    def verify?(token : String, *, purpose : String) : String?
      Messages.check_purpose(purpose)
      parts = token.split('.')
      return unless parts.size == 2
      data, signature = parts
      return unless @keys.any? { |key| Crypto::Subtle.constant_time_compare(sign(data, key), signature) }
      payload = Messages.decode?(data)
      Messages.open(String.new(payload), purpose) if payload
    end

    # Like `verify?`, but raises `InvalidMessage` instead of returning `nil`.
    def verify(token : String, *, purpose : String) : String
      verify?(token, purpose: purpose) || raise InvalidMessage.new("Invalid, expired or mismatched message")
    end

    private def sign(data : String, key : Bytes) : String
      Messages.encode(OpenSSL::HMAC.digest(:sha256, key, data))
    end
  end

  # Encrypts strings so they can be handed to a client: the client can neither
  # read nor change the value. Uses AES-256-GCM.
  #
  # ```
  # INVITES = Runcobo::MessageEncryptor.new(ENV["SESSION_SECRET"])
  #
  # token = INVITES.encrypt({team_id: 7, email: "ada@example.com"}.to_json, purpose: "invite", expires_in: 7.days)
  # INVITES.decrypt?(token, purpose: "invite") # => %({"team_id":7,"email":"ada@example.com"}), or nil
  # ```
  #
  # Every token is made for one `purpose`, and only decrypts for that purpose.
  # Create an encryptor once at startup: making one derives its keys.
  class MessageEncryptor
    SALT      = "runcobo message encryptor"
    CIPHER    = "aes-256-gcm"
    IV_BYTES  = 12
    TAG_BYTES = 16

    # `secret` encrypts new tokens; tokens encrypted with `secret` or any of
    # `old_secrets` still decrypt, so secrets can be rotated. Each secret must
    # be at least 32 bytes.
    def initialize(secret : String, *, old_secrets : Enumerable(String) = [] of String)
      @keys = Messages.derive_keys(secret, old_secrets, SALT)
    end

    # An encrypted token for `value`, valid for `purpose`, expiring after
    # `expires_in` (never, if `nil`).
    def encrypt(value : String, *, purpose : String, expires_in : Time::Span? = nil) : String
      payload = Messages.payload(value, purpose, expires_in)
      iv = Random::Secure.random_bytes(IV_BYTES)
      cipher = OpenSSL::Cipher.new(CIPHER)
      cipher.encrypt
      cipher.key = @keys.first
      cipher.iv = iv
      encrypted = IO::Memory.new
      encrypted.write(cipher.update(payload))
      encrypted.write(cipher.final)
      "#{Messages.encode(encrypted.to_slice)}.#{Messages.encode(iv)}.#{Messages.encode(cipher.gcm_tag)}"
    end

    # The value in `token`, or `nil` if it was changed, has expired or was made
    # for another purpose.
    def decrypt?(token : String, *, purpose : String) : String?
      Messages.check_purpose(purpose)
      parts = token.split('.')
      return unless parts.size == 3
      encrypted = Messages.decode?(parts[0])
      iv = Messages.decode?(parts[1])
      tag = Messages.decode?(parts[2])
      return unless encrypted && iv && tag && iv.size == IV_BYTES && tag.size == TAG_BYTES
      @keys.each do |key|
        if payload = decrypt_with(key, encrypted, iv, tag)
          return Messages.open(payload, purpose)
        end
      end
      nil
    end

    # Like `decrypt?`, but raises `InvalidMessage` instead of returning `nil`.
    def decrypt(token : String, *, purpose : String) : String
      decrypt?(token, purpose: purpose) || raise InvalidMessage.new("Invalid, expired or mismatched message")
    end

    private def decrypt_with(key : Bytes, encrypted : Bytes, iv : Bytes, tag : Bytes) : String?
      cipher = OpenSSL::Cipher.new(CIPHER)
      cipher.decrypt
      cipher.key = key
      cipher.iv = iv
      cipher.gcm_tag = tag
      decrypted = IO::Memory.new
      decrypted.write(cipher.update(encrypted))
      decrypted.write(cipher.final)
      String.new(decrypted.to_slice)
    rescue OpenSSL::Cipher::Error
      nil
    end
  end
end
