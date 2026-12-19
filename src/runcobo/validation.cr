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
      {% if flag?(:runcobo_test) %}
        Runcobo::OpenAPI::Testing.validated(request, contract.class.name)
      {% end %}
      result = case data = contract_input
               in RequestValidation::SourcedInput then contract.from_sources(data)
               in HTTP::Params                    then contract.from_params(data)
               in RequestValidation::Input        then contract.validate(data, RequestValidation::Mode::Json)
               end
      unless result.errors.empty?
        raise Failure.new(validation_issues(contract, result.errors))
      end
      result.value!
    end

    # The input every contract reads: path, query and body fields merged as
    # `Runcobo::RequestInput#merged` describes. Override it in a base action to gather
    # parameters another way, such as an older API's rules; a
    # `RequestValidation::Input` (`Hash(String, JSON::Any)`) is validated as JSON.
    protected def contract_input : RequestValidation::SourcedInput | HTTP::Params | RequestValidation::Input
      request.runcobo_input.contract_input(max_request_body_size)
    end

    # Turns a contract's errors into the issues `render_validation_errors` gets.
    # Override it to reorder or drop errors; `contract.class.fields` lists the fields
    # in declaration order.
    protected def validation_issues(contract : RequestValidation::Contract, errors : Array(RequestValidation::Error)) : Array(Issue)
      errors.map { |error| Issue.new("request", error) }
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
