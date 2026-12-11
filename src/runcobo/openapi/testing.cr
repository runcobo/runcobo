{% if flag?(:runcobo_test) %}
  require "spec"
  require "../../openapi_generator"

  # Checks requests and responses in tests against the OpenAPI declarations. `cobo test`
  # compiles it with `-Druncobo_test` when OpenAPI is enabled; other builds never
  # contain it. A mismatch fails the test run after the summary, listing each test.
  module Runcobo::OpenAPI::Testing
    class Record
      getter action : String
      getter method : String
      getter path : String
      getter context : HTTP::Server::Context
      getter renders = [] of Tuple(String, String)
      getter contracts = [] of String
      property? framework_error = false

      def initialize(@action : String, @method : String, @path : String, @context : HTTP::Server::Context)
      end
    end

    # What the declarations say, built once from the same generator as the document.
    class Plan
      getter components : Hash(String, JSON::Any)
      getter templates = {} of String => String
      getter operations : Array(OperationInfo)

      def initialize(generator : Generator, template_paths : Array(String))
        keys = template_paths.compact_map { |path| generator.register_template(path).try { |key| {path, key} } }
        document = generator.document
        @components = document["components"]?.try(&.["schemas"]?).try(&.as_h) || {} of String => JSON::Any
        keys.each { |path, key| generator.component_name(key).try { |name| @templates[path] = name } }
        @operations = generator.operation_infos
      end

      def operation(action : String, method : String, path : String) : OperationInfo?
        @operations.find do |info|
          info.action == action && info.method == method &&
            Regex.new("\\A" + info.url.gsub(/[:*]([A-Za-z_][A-Za-z0-9_]*)/) { |match| match.starts_with?('*') ? ".*" : "[^/]+" } + "\\z").matches?(path)
        end
      end
    end

    @@records = [] of Record
    @@violations = [] of String
    @@example = ""
    @@plan : Plan? = nil
    @@loaded = false

    def self.plan : Plan?
      return @@plan if @@loaded
      @@loaded = true
      return unless Config.enabled?(Path[Dir.current])
      templates = Runcobo::OpenAPI.templates
      generator = Generator.new(Path[Dir.current], Config.load(Path[Dir.current]), Runcobo::OpenAPI.actions, templates,
        Runcobo::Action::ROUTES, Runcobo::OpenAPI.view_root)
      @@plan = Plan.new(generator, templates.map(&.path))
    end

    def self.dispatch(context : HTTP::Server::Context, action : String, method : String) : Nil
      @@records << Record.new(action, method, context.request.path, context)
    end

    def self.rendered(context : HTTP::Server::Context, template : String, body : String) : Nil
      record_for(context.request).try &.renders.<<({template, body})
    end

    def self.validated(request : HTTP::Request, contract : String) : Nil
      record_for(request).try &.contracts.<<(contract)
    end

    def self.framework_error(request : HTTP::Request) : Nil
      record_for(request).try &.framework_error = true
    end

    def self.start(example : String) : Nil
      @@example = example
      @@records.clear
    end

    def self.finish : Nil
      records = @@records.dup
      @@records.clear
      plan = self.plan || return
      records.each { |record| check(plan, record) }
    end

    def self.report : Nil
      return if @@violations.empty?
      STDERR.puts "\nOpenAPI declarations do not match what the tests did (#{@@violations.size}):"
      @@violations.each { |violation| STDERR.puts "  #{violation}" }
      exit 1
    end

    private def self.record_for(request : HTTP::Request) : Record?
      @@records.reverse_each.find { |record| record.context.request.same?(request) }
    end

    private def self.check(plan : Plan, record : Record) : Nil
      info = plan.operation(record.action, record.method, record.path) || return
      label = "#{record.method} #{record.path} (#{record.action})"
      status = record.context.response.status_code
      unless record.framework_error? || status == 500 || info.statuses.includes?(status)
        violation(label, "responded #{status}, which is not declared; add response #{status}, desc: \"...\" to the openapi block")
      end
      record.renders.each do |template, body|
        name = plan.templates[template]? || next
        value = JSON.parse(body) rescue next
        errors = SchemaCheck.errors(JSON::Any.new({"$ref" => JSON::Any.new(SchemaCheck::REF_PREFIX + name)}), value, plan.components)
        errors.each { |error| violation(label, "#{template}.jbuilder: #{error}") }
      end
      if contract = info.contract
        record.contracts.each do |used|
          violation(label, "validates #{used}, but the documented contract is #{contract.name}") unless used == contract.name
        end
      elsif !record.contracts.empty?
        violation(label, "validates #{record.contracts.first}, but the operation documents no contract; add request #{record.contracts.first}")
      end
      request = record.context.request
      input = request.runcobo_input? || return
      query = HTTP::Params.parse(request.query || "").map { |key, _| key }.uniq
      body = input.openapi_body_keys
      info.locations.each do |field, location|
        if location == "query" && body.includes?(field) && !query.includes?(field)
          violation(label, "#{field} should be in query, but the test sent it in the body")
        elsif location == "body" && query.includes?(field) && !body.includes?(field)
          violation(label, "#{field} should be in the body, but the test sent it in the query")
        end
      end
      input.openapi_file_names.each do |name|
        violation(label, "the request uploads #{name}, which has no file declaration") unless info.files.has_key?(name)
      end
    end

    private def self.violation(label : String, message : String) : Nil
      @@violations << "#{@@example}: #{label}: #{message}"
    end

    # Checks each test's requests after it runs; reports once the summary is printed.
    def self.install : Nil
      Spec.around_each do |example|
        file = example.example.file.lchop("#{Dir.current}/")
        start("#{file}:#{example.example.line} #{example.example.description}")
        example.run
        finish
      end
      Spec.after_suite { at_exit { report } }
    end
  end

  Runcobo::OpenAPI::Testing.install
{% end %}
