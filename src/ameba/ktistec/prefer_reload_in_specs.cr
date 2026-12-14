require "ameba"

module Ameba::Rule::Ktistec
  # Prefers `model.reload!` over `Model.find(model.id)` in specs.
  #
  # When a spec needs a second instance, disable the rule inline.
  #
  class PreferReloadInSpecs < Base
    properties do
      description "Prefer `model.reload!` over `Model.find(model.id)` in specs."
      enabled true
    end

    MSG = "Prefer `%s.reload!`."

    def test(source)
      return unless source.path.ends_with?("_spec.cr")
      return if source.path.includes?("spec/framework/")

      AST::NodeVisitor.new self, source
    end

    def test(source, node : Crystal::Call)
      return unless node.name == "find"
      return unless node.args.size == 1 && node.named_args.nil?

      arg = node.args.first
      return unless arg.is_a?(Crystal::Call) && arg.name == "id"

      if (model = arg.obj)
        issue_for node, MSG % model
      end
    end
  end
end
