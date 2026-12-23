# Loaded only by the temporary program `cobo openapi` builds; applications never require it.
require "./runcobo"
require "./openapi/generator"

module Runcobo::OpenAPI
  # Every concrete public action with its declaration, collected once the whole program
  # is known.
  def self.actions : Hash(String, ActionSource)
    {% begin %}
      {
        {% for klass in Runcobo::Action.all_subclasses.reject { |klass| klass.abstract? || klass.private? } %}
          {{klass.name.stringify}} => ActionSource.new(::{{klass}}.openapi_declaration, ::{{klass}}.openapi_convention_contract, ::{{klass}}.openapi_source_file, ::{{klass}}.openapi_source_lines),
        {% end %}
      } of String => ActionSource
    {% end %}
  end

  # Templates of the configured jbuilder root, with their `openapi` declarations.
  def self.templates : Array(Jbuilder::OpenAPI::Template)
    {% begin %}
      {% options = ::Runcobo.resolve.has_constant?("VIEW_OPTIONS") ? ::Runcobo.resolve.constant("VIEW_OPTIONS") : nil %}
      {% if options && options[:engine] == :jbuilder %}
        Jbuilder.openapi_templates({{options[:root]}})
      {% else %}
        [] of Jbuilder::OpenAPI::Template
      {% end %}
    {% end %}
  end

  def self.view_root : String?
    {% begin %}
      {% options = ::Runcobo.resolve.has_constant?("VIEW_OPTIONS") ? ::Runcobo.resolve.constant("VIEW_OPTIONS") : nil %}
      {{options ? options[:root] : nil}}
    {% end %}
  end

  def self.generate(root : Path, mode : String = "write", argument : String? = nil) : Nil
    Generator.run(root, actions, templates, Runcobo::Action::ROUTES, view_root, mode, argument)
  end
end
