require "request_validation"
require "./request_input"

module Runcobo
  module Validation
    struct Issue
      include JSON::Serializable

      getter source : String
      getter path : Array(RequestValidation::PathSegment)
      getter code : Symbol
      getter params : Hash(String, RequestValidation::ErrorParam)

      def initialize(@source : String, error : RequestValidation::Error)
        @path = error.path.dup
        @code = error.code
        @params = error.params.dup
      end
    end

    class Failure < Exception
      getter issues : Array(Issue)
      getter status_code : Int32

      def initialize(@issues : Array(Issue), @status_code : Int32 = 422)
        super("Request validation failed")
      end
    end

    class RequestError < Failure
      getter issue : Issue

      def initialize(source : String, code : Symbol, status_code : Int32)
        @issue = Issue.new(source, RequestValidation::Error.new([] of RequestValidation::PathSegment, code))
        super([@issue], status_code)
      end
    end

    # Opt in with before read_input to check bodies even without a contract.
    protected def read_input
      request.runcobo_input.merged(max_request_body_size)
      continue
    end

    protected def upload(name : String) : UploadFile
      request.runcobo_input.upload(name, max_request_body_size)
    end

    protected def uploads(name : String) : Array(UploadFile)
      request.runcobo_input.uploads(name, max_request_body_size)
    end

    # All contract entries share source reading, native conversion and failure handling.
    protected def validate(type : T.class, *, strict = false) forall T
      validate(T.new(unknown_keys: strict ? RequestValidation::UnknownKeys::Reject : RequestValidation::UnknownKeys::Strip))
    end

    # Validates the whole request (path, query and body) against a contract instance,
    # for contracts that need constructor arguments.
    protected def validate(contract : RequestValidation::Contract)
      data = request.runcobo_input.contract_input(max_request_body_size)
      result = data.is_a?(RequestValidation::SourcedInput) ? contract.from_sources(data) : contract.from_params(data)
      unless result.errors.empty?
        raise Failure.new(result.errors.map { |error| Issue.new("request", error) })
      end
      result.value!
    end

    # Override per action when a larger or smaller request body is required.
    def max_request_body_size : Int64
      request.runcobo_input.max_body_size
    end

    protected def render_validation_errors(issues : Array(Validation::Issue), *, status_code : Int32) : HTTP::Server::Context
      render_json({errors: issues}, status_code: status_code)
    end
  end
end
