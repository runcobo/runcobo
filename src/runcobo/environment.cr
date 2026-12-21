module Runcobo
  # The environment the application runs in, from `RUNCOBO_ENV`.
  #
  # `cobo dev`, `cobo task`, `cobo runner` and `cobo console` set it to the
  # environment they run in, and `cobo test` sets it to `test`. Unset or empty,
  # it is `development`, and the startup log warns about it, so a deployment
  # must set it: the systemd units and Dockerfile from `cobo add deploy` set
  # `RUNCOBO_ENV=production`, and a staging server sets `RUNCOBO_ENV=staging`.
  #
  # Staging should behave like production, so turn production behavior off with
  # `local?` (development or test), not `production?`, which is false on staging.
  # ```
  # Runcobo.env          # => "development" under `cobo dev`
  # Runcobo.development? # => true
  # Runcobo.local?       # => true
  # ```
  def self.env : String
    ENV["RUNCOBO_ENV"]?.presence || "development"
  end

  # Whether `RUNCOBO_ENV` names the environment, rather than `env` falling back
  # to `development`.
  def self.env_set? : Bool
    !ENV["RUNCOBO_ENV"]?.presence.nil?
  end

  def self.development? : Bool
    env == "development"
  end

  def self.test? : Bool
    env == "test"
  end

  def self.staging? : Bool
    env == "staging"
  end

  def self.production? : Bool
    env == "production"
  end

  # True in development and test, the environments that run on a developer's
  # machine; false on staging, production and any other deployment.
  def self.local? : Bool
    development? || test?
  end
end
