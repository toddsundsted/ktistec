require "spectator"
require "ameba"

require "../../../src/ameba/ktistec/prefer_reload_in_specs"

Spectator.describe Ameba::Rule::Ktistec::PreferReloadInSpecs do
  let(rule) { described_class.new }

  let(code) { "" }

  let(path) { "spec/models/object_spec.cr" }

  let(source) { Ameba::Source.new(code, path) }

  before_each { rule.test(source) }

  context "given find with the id of a model" do
    let(code) { "Model.find(model.id)" }

    it "reports the call" do
      expect(source.issues.size).to eq(1)
    end

    it "suggests reload!" do
      expect(source.issues.first.message).to eq("Prefer `model.reload!`.")
    end

    context "in a framework spec" do
      let(path) { "spec/framework/model_spec.cr" }

      it "does not report the call" do
        expect(source.issues).to be_empty
      end
    end

    context "in a file that is not a spec" do
      let(path) { "src/models/object.cr" }

      it "does not report the call" do
        expect(source.issues).to be_empty
      end
    end
  end

  context "given find with a bare id" do
    let(code) { "Model.find(id)" }

    it "does not report the call" do
      expect(source.issues).to be_empty
    end
  end

  context "given find with a block" do
    let(code) { "models.find { |model| model.id }" }

    it "does not report the call" do
      expect(source.issues).to be_empty
    end
  end

  context "given find?" do
    let(code) { "Model.find?(model.id)" }

    it "does not report the call" do
      expect(source.issues).to be_empty
    end
  end

  context "given find with an additional named argument" do
    let(code) { "Model.find(model.id, include_deleted: true)" }

    it "does not report the call" do
      expect(source.issues).to be_empty
    end
  end

  context "given find with an attribute other than the id" do
    let(code) { "Model.find(model.iri)" }

    it "does not report the call" do
      expect(source.issues).to be_empty
    end
  end
end
