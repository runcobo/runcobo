module Runcobo
  # Filters run around an action's `call` block:
  #
  # ```
  # before authenticate
  # after record_metrics
  # skip authenticate # in a subclass
  # ```
  #
  # A filter that returns `byebye` halts the request: the remaining filters, the
  # `call` block and, for before filters, the after filters are skipped.
  #
  # An action copies its parent's filters when it is defined, so in a class that holds
  # its own actions, filters go above them; anything else is a compile error.
  module Filters
    class Byebye
    end

    def byebye
      Runcobo::Filters::Byebye.new
    end

    macro before(method)
      check_above_actions "before {{method.id}}"
      {% BEFORE_FILTERS << method.id %}
    end

    macro after(method)
      check_above_actions "after {{method.id}}"
      {% AFTER_FILTERS << method.id %}
    end

    # Skips an inherited before or after filter by name.
    macro skip(method)
      check_above_actions "skip {{method.id}}"
      {% SKIPPED_FILTERS << method.id %}
    end

    macro included
      BEFORE_FILTERS  = [] of Crystal::Macros::MacroId
      AFTER_FILTERS   = [] of Crystal::Macros::MacroId
      SKIPPED_FILTERS = [] of Crystal::Macros::MacroId

      # Defined in every class so an inherited `call` runs the subclass's own filters.
      protected def run_before_filters
        check_skipped_filters
        call_filters BEFORE_FILTERS
      end

      protected def run_after_filters
        call_filters AFTER_FILTERS
      end

      macro inherited
        # :nodoc:
        BEFORE_FILTERS = [] of Crystal::Macros::MacroId
        # :nodoc:
        AFTER_FILTERS = [] of Crystal::Macros::MacroId
        # :nodoc:
        SKIPPED_FILTERS = [] of Crystal::Macros::MacroId
        inherit_filters

        protected def run_before_filters
          check_skipped_filters
          call_filters BEFORE_FILTERS
        end

        protected def run_after_filters
          call_filters AFTER_FILTERS
        end
      end
    end

    # :nodoc:
    macro check_above_actions(declaration)
      {% action = @type.subclasses.find(&.name.starts_with?("#{@type.name}::")) %}
      {% if action %}
        {% raise "#{declaration.id} must be written above the actions of #{@type}; #{action} would not get it" %}
      {% end %}
    end

    # :nodoc:
    macro check_skipped_filters
      {% for method in SKIPPED_FILTERS %}
        {% unless BEFORE_FILTERS.includes?(method) || AFTER_FILTERS.includes?(method) %}
          {% raise "skip #{method}: no such filter is declared on #{@type}" %}
        {% end %}
      {% end %}
    end

    # :nodoc:
    macro call_filters(filters)
      {% for method in filters.resolve.reject { |x| SKIPPED_FILTERS.includes?(x) } %}
        %result = {{ method }}
        return %result if %result.is_a?(Runcobo::Filters::Byebye)
      {% end %}
      nil
    end

    # :nodoc:
    macro inherit_filters
      \{% for v in @type.ancestors.first.constant(:BEFORE_FILTERS) %}
        \{% BEFORE_FILTERS << v %}
      \{% end %}
      \{% for v in @type.ancestors.first.constant(:AFTER_FILTERS) %}
        \{% AFTER_FILTERS << v %}
      \{% end %}
      \{% for v in @type.ancestors.first.constant(:SKIPPED_FILTERS) %}
        \{% SKIPPED_FILTERS << v %}
      \{% end %}
    end
  end
end
