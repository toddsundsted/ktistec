require "json"
require "yaml"

require "../../src/framework/model"

require "../spec_helper/base"

class FooBarModel
  include Ktistec::Model
  include Ktistec::Model::Deletable
  include Ktistec::Model::Undoable

  @[Persistent]
  property foo : String? = "Foo"
  validates foo do
    # no op
  end

  @[Persistent]
  property bar : String?
  validates bar do
    # no op
  end

  def validate_model
    errors["instance"] = ["foo or bar is quux"] if [foo, bar].compact.any? { |a| a.downcase == "quux" }
  end

  @[Persistent]
  property not_nil_model_id : Int64?

  belongs_to not_nil, class_name: NotNilModel, foreign_key: not_nil_model_id, inverse_of: foo_bar_models
  has_one not_nil_model, inverse_of: foo_bar
end

class NotNilModel
  include Ktistec::Model
  include Ktistec::Model::Deletable
  include Ktistec::Model::Undoable

  @[Persistent]
  property key : String = "Key"
  validates key { "is not capitalized" unless key.starts_with?(/[A-Z]/) }

  @[Persistent]
  property val : String
  validates val { "is not capitalized" unless val.starts_with?(/[A-Z]/) }

  def validate_model
    errors["instance"] = ["key is equal to val"] if key == val
  end

  @[Persistent]
  property foo_bar_model_id : Int64?

  belongs_to foo_bar, class_name: FooBarModel, foreign_key: foo_bar_model_id, inverse_of: not_nil_model
  has_many foo_bar_models, inverse_of: not_nil
end

class DerivedModel < FooBarModel
  @@table_name = "foo_bar_models"

  derived index : Int64?, aliased_to: not_nil_model_id

  derived name : String?, aliased_to: bar
end

class AnotherModel < NotNilModel
  @@table_name = "not_nil_models"

  derived index : Int64?, aliased_to: foo_bar_model_id

  derived name : String, aliased_to: val
end

class UnionAssociationModel
  include Ktistec::Model

  @[Assignable]
  property model_id : Int64
  belongs_to model, class_name: FooBarModel | NotNilModel
end

class QueryModel
  include Ktistec::Model

  @[Assignable]
  property foo : String?

  @[Assignable]
  property bar : String?

  def self.query_with_cursor(*args_, **opts)
    super(*args_, **opts)
  end

  def self.query_with_keyset_cursor(*args_, **opts)
    super(*args_, **opts)
  end

  def self.query_all(*args, **opts)
    super(*args, **opts)
  end

  def self.query_one(*args, **opts)
    super(*args, **opts)
  end
end

class ToggleModel
  include Ktistec::Model

  @[Persistent]
  @[Excludable]
  property xyz_at : Time?
end

abstract class AbstractModel
  include Ktistec::Model

  @@table_name = "models"
end

Spectator.describe Ktistec::Model do
  before_each do
    Ktistec.database.exec <<-SQL
      CREATE TABLE IF NOT EXISTS foo_bar_models (
        id integer PRIMARY KEY AUTOINCREMENT,
        deleted_at datetime,
        undone_at datetime,
        not_nil_model_id integer,
        foo text,
        bar text
      )
    SQL
    Ktistec.database.exec <<-SQL
      CREATE TABLE IF NOT EXISTS not_nil_models (
        id integer PRIMARY KEY AUTOINCREMENT,
        deleted_at datetime,
        undone_at datetime,
        foo_bar_model_id integer,
        key text NOT NULL,
        val text NOT NULL
      )
    SQL
    Ktistec.database.exec <<-SQL
      CREATE TABLE IF NOT EXISTS models (
        id integer PRIMARY KEY AUTOINCREMENT
      )
    SQL
  end
  after_each do
    Ktistec.database.exec "DROP TABLE IF EXISTS foo_bar_models"
    Ktistec.database.exec "DROP TABLE IF EXISTS not_nil_models"
    Ktistec.database.exec "DROP TABLE IF EXISTS models"
  end

  describe ".table_name" do
    it "returns the table name" do
      expect(FooBarModel.table_name).to eq("foo_bar_models")
    end

    it "returns the table name" do
      expect(DerivedModel.table_name).to eq("foo_bar_models")
    end
  end

  describe "#table_name" do
    it "returns the table name" do
      expect(FooBarModel.new.table_name).to eq("foo_bar_models")
    end

    it "returns the table name" do
      expect(DerivedModel.new.table_name).to eq("foo_bar_models")
    end
  end

  describe ".values" do
    it "raises an error if column doesn't exist" do
      expect { QueryModel.values(xyz: 123) }.to raise_error(Ktistec::Model::ColumnError)
    end

    it "does not treat toggles as columns" do
      expect(QueryModel.values(include_xyz: true)).to be_empty
    end
  end

  describe ".conditions" do
    it "raises an error if column doesn't exist" do
      expect { QueryModel.conditions(xyz: 123) }.to raise_error(Ktistec::Model::ColumnError)
    end

    it "does not treat toggles as columns" do
      expect(QueryModel.conditions(include_xyz: true)).to eq("1")
    end

    it "excludes nothing" do
      expect(QueryModel.conditions).to eq("1")
    end

    it "excludes deleted instances" do
      expect(FooBarModel.conditions).to contain(%Q|"deleted_at" IS NULL|)
    end

    it "includes deleted instances if explicitly specified" do
      expect(FooBarModel.conditions(include_deleted: true)).not_to contain(%Q|"deleted_at" IS NULL|)
    end

    it "excludes deleted instances unless the toggle is `true`" do
      expect(FooBarModel.conditions(include_deleted: "true")).to contain(%Q|"deleted_at" IS NULL|)
    end

    it "excludes undone instances" do
      expect(FooBarModel.conditions).to contain(%Q|"undone_at" IS NULL|)
    end

    it "includes undone instances if explicitly specified" do
      expect(FooBarModel.conditions(include_undone: true)).not_to contain(%Q|"undone_at" IS NULL|)
    end

    it "excludes undone instances unless the toggle is `true`" do
      expect(FooBarModel.conditions(include_undone: "true")).to contain(%Q|"undone_at" IS NULL|)
    end
  end

  describe ".all_subtypes" do
    it "returns type and all subtypes" do
      expect(FooBarModel.all_subtypes).to contain("FooBarModel", "DerivedModel")
    end

    it "returns type and all subtypes" do
      expect(NotNilModel.all_subtypes).to contain("NotNilModel", "AnotherModel")
    end

    it "excludes abstract types" do
      expect(AbstractModel.all_subtypes).to be_empty
    end
  end

  describe ".query_with_cursor" do
    before_each do
      Ktistec.database.exec <<-SQL
        CREATE TABLE IF NOT EXISTS query_models (
          id integer PRIMARY KEY AUTOINCREMENT,
          foo text,
          bar text
        )
      SQL
      5.times do |i|
        Ktistec.database.exec %Q|INSERT INTO query_models (id) VALUES (?)|, i + 1
      end
    end
    after_each do
      Ktistec.database.exec "DROP TABLE IF EXISTS query_models"
    end

    let(base_query) { "SELECT id FROM query_models WHERE %{cursor_condition}" }

    context "first page" do
      it "returns items" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id")
        expect(result.map(&.id)).to eq([5, 4, 3, 2, 1])
      end

      it "respects the limit" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", limit: 2)
        expect(result.map(&.id)).to eq([5, 4])
      end

      it "sets `cursor_start` to the first item's id" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", limit: 2)
        expect(result.cursor_start).to eq(5)
      end

      it "sets `cursor_end` to the last item's id" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", limit: 2)
        expect(result.cursor_end).to eq(4)
      end

      it "sets `has_prev?` to false" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", limit: 2)
        expect(result.has_prev?).to be_false
      end

      it "sets `has_next?` to true" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", limit: 2)
        expect(result.has_next?).to be_true
      end

      it "sets `has_next?` to false" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", limit: 5)
        expect(result.has_next?).to be_false
      end
    end

    context "forward navigation" do
      it "returns items less than `max_id`" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", max_id: 4_i64)
        expect(result.map(&.id)).to eq([3, 2, 1])
      end

      it "respects the limit" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", max_id: 4_i64, limit: 1)
        expect(result.map(&.id)).to eq([3])
      end

      it "sets `has_prev?` to true" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", max_id: 4_i64)
        expect(result.has_prev?).to be_true
      end

      it "sets `has_next?` to true" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", max_id: 4_i64, limit: 1)
        expect(result.has_next?).to be_true
      end

      it "sets `has_next?` to false" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", max_id: 4_i64, limit: 5)
        expect(result.has_next?).to be_false
      end
    end

    context "backward navigation" do
      it "returns items greater than `min_id`" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", min_id: 2_i64)
        expect(result.map(&.id)).to eq([5, 4, 3])
      end

      it "respects the limit" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", min_id: 1_i64, limit: 2)
        expect(result.map(&.id)).to eq([3, 2])
      end

      it "sets `has_next?` to true" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", min_id: 2_i64)
        expect(result.has_next?).to be_true
      end

      it "sets `has_prev?` to true" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", min_id: 1_i64, limit: 2)
        expect(result.has_prev?).to be_true
      end

      it "sets `has_prev?` to false" do
        result = QueryModel.query_with_cursor(base_query, cursor_column: "id", min_id: 2_i64, limit: 5)
        expect(result.has_prev?).to be_false
      end
    end

    context "with bound arguments" do
      let(filtered_query) { "SELECT id FROM query_models WHERE id <> ? AND %{cursor_condition}" }

      it "accepts positional arguments" do
        result = QueryModel.query_with_cursor(filtered_query, 3, cursor_column: "id")
        expect(result.map(&.id)).to eq([5, 4, 2, 1])
      end

      it "accepts arguments via `args`" do
        result = QueryModel.query_with_cursor(filtered_query, args: [3], cursor_column: "id")
        expect(result.map(&.id)).to eq([5, 4, 2, 1])
      end
    end
  end

  describe ".query_with_keyset_cursor" do
    before_each do
      Ktistec.database.exec <<-SQL
        CREATE TABLE IF NOT EXISTS query_models (
          id integer PRIMARY KEY AUTOINCREMENT,
          foo text,
          bar text
        )
      SQL
      # `foo` is the leading (non-unique) position column. `id` the unique tiebreak.
      [{1, "a"}, {2, "a"}, {3, "b"}, {4, "b"}, {5, "c"}].each do |(id, foo)|
        Ktistec.database.exec %Q|INSERT INTO query_models (id, foo) VALUES (?, ?)|, id, foo
      end
    end
    after_each do
      Ktistec.database.exec "DROP TABLE IF EXISTS query_models"
    end

    let(base_query) { "SELECT id FROM query_models WHERE %{cursor_condition}" }

    context "first page" do
      it "returns items in keyset order" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"})
        expect(result.map(&.id)).to eq([5, 4, 3, 2, 1])
      end

      it "respects the limit" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, limit: 2)
        expect(result.map(&.id)).to eq([5, 4])
      end

      it "sets `cursor_start` to the first item's id" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, limit: 2)
        expect(result.cursor_start).to eq(5)
      end

      it "sets `cursor_end` to the last item's id" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, limit: 2)
        expect(result.cursor_end).to eq(4)
      end

      it "sets `has_prev?` to false" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, limit: 2)
        expect(result.has_prev?).to be_false
      end

      it "sets `has_next?` to true" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, limit: 2)
        expect(result.has_next?).to be_true
      end

      it "sets `has_next?` to false" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, limit: 5)
        expect(result.has_next?).to be_false
      end
    end

    context "forward navigation" do
      it "returns items less than `max_cursor`" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, max_cursor: {"b", 4_i64})
        expect(result.map(&.id)).to eq([3, 2, 1])
      end

      it "respects the limit" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, max_cursor: {"b", 4_i64}, limit: 1)
        expect(result.map(&.id)).to eq([3])
      end

      it "sets `has_prev?` to true" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, max_cursor: {"b", 4_i64})
        expect(result.has_prev?).to be_true
      end

      it "sets `has_next?` to true" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, max_cursor: {"b", 4_i64}, limit: 1)
        expect(result.has_next?).to be_true
      end

      it "sets `has_next?` to false" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, max_cursor: {"b", 4_i64}, limit: 5)
        expect(result.has_next?).to be_false
      end
    end

    context "backward navigation" do
      it "returns items greater than `min_cursor`" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, min_cursor: {"a", 2_i64})
        expect(result.map(&.id)).to eq([5, 4, 3])
      end

      it "respects the limit" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, min_cursor: {"a", 1_i64}, limit: 2)
        expect(result.map(&.id)).to eq([3, 2])
      end

      it "sets `has_next?` to true" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, min_cursor: {"a", 2_i64})
        expect(result.has_next?).to be_true
      end

      it "sets `has_prev?` to true" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, min_cursor: {"a", 1_i64}, limit: 2)
        expect(result.has_prev?).to be_true
      end

      it "sets `has_prev?` to false" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"foo", "id"}, min_cursor: {"a", 2_i64}, limit: 5)
        expect(result.has_prev?).to be_false
      end
    end

    context "single-column keyset" do
      it "orders by the single column" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"id"})
        expect(result.map(&.id)).to eq([5, 4, 3, 2, 1])
      end

      it "pages with a single-element `max_cursor`" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"id"}, max_cursor: {4_i64})
        expect(result.map(&.id)).to eq([3, 2, 1])
      end

      it "pages with a single-element `min_cursor`" do
        result = QueryModel.query_with_keyset_cursor(base_query, cursor_columns: {"id"}, min_cursor: {2_i64})
        expect(result.map(&.id)).to eq([5, 4, 3])
      end
    end

    context "with bound arguments" do
      let(filtered_query) { "SELECT id FROM query_models WHERE id <> ? AND %{cursor_condition}" }

      it "accepts positional arguments" do
        result = QueryModel.query_with_keyset_cursor(filtered_query, 3, cursor_columns: {"foo", "id"})
        expect(result.map(&.id)).to eq([5, 4, 2, 1])
      end

      it "accepts arguments via `args`" do
        result = QueryModel.query_with_keyset_cursor(filtered_query, args: [3], cursor_columns: {"foo", "id"})
        expect(result.map(&.id)).to eq([5, 4, 2, 1])
      end
    end
  end

  describe ".query_all" do
    it "includes the additional columns" do
      query = %Q|SELECT 0, 'foo', 'bar', ?, ?|
      expect(QueryModel.query_all(query, additional_columns: {foo: String, bar: String})).to eq([QueryModel.new(id: 0_i64, foo: "foo", bar: "bar")])
    end
  end

  describe ".query_one" do
    it "includes the additional columns" do
      query = %Q|SELECT 0, 'foo', 'bar', ?, ?|
      expect(QueryModel.query_one(query, additional_columns: {foo: String, bar: String})).to eq(QueryModel.new(id: 0_i64, foo: "foo", bar: "bar"))
    end
  end

  describe ".new" do
    it "creates a new instance" do
      expect(FooBarModel.new.foo).to eq("Foo")
    end

    it "bulk assigns properties" do
      expect(NotNilModel.new(val: "Val").val).to eq("Val")
    end

    it "bulk assigns properties" do
      expect(FooBarModel.new({"foo" => "Foo"}).foo).to eq("Foo")
    end

    it "supports assignment of nil" do
      expect(FooBarModel.new(foo: nil).foo).to be_nil
    end

    let(foo_bar) { FooBarModel.new.save }
    let(not_nil) { NotNilModel.new(val: "Val").save }

    it "assigns belongs_to associations" do
      expect(NotNilModel.new(val: "Val", foo_bar: foo_bar).foo_bar_model_id).to eq(foo_bar.id)
    end

    it "assigns belongs_to associations" do
      expect(FooBarModel.new({"not_nil" => not_nil}).not_nil_model_id).to eq(not_nil.id)
    end

    it "raises an error if property type is wrong" do
      expect { NotNilModel.new(val: 1) }.to raise_error(Ktistec::Model::TypeError, /is not a String/)
    end

    it "raises an error if property type is wrong" do
      expect { FooBarModel.new({"foo" => 2}) }.to raise_error(Ktistec::Model::TypeError, /is not a String or Nil/)
    end

    it "raises an error if a non-nilable property is not assigned" do
      expect { NotNilModel.new(key: "Key") }.to raise_error(Ktistec::Model::TypeError, /must be assigned/)
    end

    it "raises an error if a non-nilable property is not assigned" do
      expect { NotNilModel.new({"key" => "Key"}) }.to raise_error(Ktistec::Model::TypeError, /must be assigned/)
    end

    it "does not raise an error if the non-nilable property is assigned via an alias" do
      expect { AnotherModel.new(name: "Name") }.not_to raise_error(Ktistec::Model::TypeError)
    end

    it "does not raise an error if the non-nilable property is assigned via an association" do
      expect { UnionAssociationModel.new(model: foo_bar) }.not_to raise_error(Ktistec::Model::TypeError)
    end

    it "raises an error if strict is true and property is not a property" do
      expect { NotNilModel.new(foo: "Foo", _strict: true) }.to raise_error(Ktistec::Model::TypeError, /is not a property/)
    end

    it "raises an error if strict is true and property is not a property" do
      expect { FooBarModel.new({"key" => "Key"}, _strict: true) }.to raise_error(Ktistec::Model::TypeError, /is not a property/)
    end
  end

  describe "#assign" do
    it "bulk assigns properties" do
      expect(FooBarModel.new.assign(foo: "").foo).to eq("")
    end

    it "bulk assigns properties" do
      expect(NotNilModel.new(val: "").assign(val: "Val").val).to eq("Val")
    end

    it "bulk assigns properties" do
      expect(FooBarModel.new(foo: "").assign({"foo" => "Foo"}).foo).to eq("Foo")
    end

    it "supports assignment of nil" do
      expect(FooBarModel.new(foo: "Foo").assign(foo: nil).foo).to be_nil
    end

    let(foo_bar) { FooBarModel.new.save }

    it "assigns belongs_to associations" do
      expect(NotNilModel.new(val: "Val").assign(foo_bar: foo_bar).foo_bar_model_id).to eq(foo_bar.id)
    end

    let(not_nil) { NotNilModel.new(val: "Val").save }

    it "assigns has_one associations" do
      expect { foo_bar.assign(not_nil_model: not_nil) }.to change { not_nil.foo_bar_model_id }
    end

    it "assigns has_many associations" do
      expect { not_nil.assign(foo_bar_models: [foo_bar]) }.to change { foo_bar.not_nil_model_id }
    end

    it "raises an error if property type is wrong" do
      expect { NotNilModel.new(val: "").assign(val: 1) }.to raise_error(Ktistec::Model::TypeError, /is not a String/)
    end

    it "raises an error if property type is wrong" do
      expect { FooBarModel.new(foo: "").assign({"foo" => 2}) }.to raise_error(Ktistec::Model::TypeError, /is not a String or Nil/)
    end

    it "raises an error if strict is true and property is not a property" do
      expect { NotNilModel.new(val: "").assign(foo: "Foo", _strict: true) }.to raise_error(Ktistec::Model::TypeError, /is not a property/)
    end

    it "raises an error if strict is true and property is not a property" do
      expect { FooBarModel.new(foo: "").assign({"key" => "Key"}, _strict: true) }.to raise_error(Ktistec::Model::TypeError, /is not a property/)
    end

    # assigns a new property value

    it "indicates the property value is changed" do
      expect { not_nil.assign(val: "VAL") }.to change { not_nil.changed?(:val) }.from(false).to(true)
    end

    it "indicates the property value is changed" do
      expect { foo_bar.assign({"foo" => "FOO"}) }.to change { foo_bar.changed?(:foo) }.from(false).to(true)
    end

    # reassigns the existing property value

    it "indicates the property value is not changed" do
      expect { not_nil.assign(val: "Val") }.not_to change { not_nil.changed?(:val) }
    end

    it "indicates the property value is not changed" do
      expect { foo_bar.assign({"foo" => "Foo"}) }.not_to change { foo_bar.changed?(:foo) }
    end
  end

  describe "#==" do
    it "returns true if all properties are equal" do
      a = FooBarModel.new(foo: "Foo")
      b = FooBarModel.new(foo: "Foo")
      expect(a).to eq(b)
    end

    it "returns true if all properties are equal" do
      a = NotNilModel.new(val: "Val")
      b = NotNilModel.new(val: "Val")
      expect(a).to eq(b)
    end
  end

  describe "#hash" do
    it "returns the hash" do
      a = FooBarModel.new(foo: "Foo")
      b = FooBarModel.new(foo: "Foo")
      expect(a.hash).to eq(b.hash)
    end

    it "returns the hash" do
      a = NotNilModel.new(val: "Val")
      b = NotNilModel.new(val: "Val")
      expect(a.hash).to eq(b.hash)
    end
  end

  describe ".empty?" do
    it "returns true" do
      expect(FooBarModel.empty?).to be_true
    end

    it "returns true" do
      expect(NotNilModel.empty?).to be_true
    end
  end

  describe ".count" do
    before_each do
      FooBarModel.new.save
      NotNilModel.new(val: "Val").save
    end

    it "returns the count of persisted instances" do
      expect(FooBarModel.count).to eq(1)
    end

    it "returns the count of matching instances" do
      expect(FooBarModel.count(foo: "", bar: "")).to eq(0)
    end

    it "returns the count of matching instances" do
      expect(FooBarModel.count({"foo" => "", "bar" => ""})).to eq(0)
    end

    it "returns the count of persisted instances" do
      expect(NotNilModel.count).to eq(1)
    end

    it "returns the count of matching instances" do
      expect(NotNilModel.count(val: "")).to eq(0)
    end

    it "returns the count of matching instances" do
      expect(NotNilModel.count({"val" => ""})).to eq(0)
    end

    context "given a deleted instance" do
      before_each { FooBarModel.new(bar: "Bar").save.delete! }

      it "excludes the deleted instance" do
        expect(FooBarModel.count(bar: "Bar")).to eq(0)
      end

      it "excludes the deleted instance" do
        expect(FooBarModel.count({"bar" => "Bar"})).to eq(0)
      end

      it "includes the deleted instance" do
        expect(FooBarModel.count(bar: "Bar", include_deleted: true)).to eq(1)
      end

      it "includes the deleted instance" do
        expect(FooBarModel.count({"bar" => "Bar"}, include_deleted: true)).to eq(1)
      end
    end
  end

  describe ".all" do
    it "returns all persisted instances" do
      saved_model = FooBarModel.new.save
      expect(FooBarModel.all).to eq([saved_model])
    end

    it "returns all persisted instances" do
      saved_model = NotNilModel.new(val: "Val").save
      expect(NotNilModel.all).to eq([saved_model])
    end
  end

  describe ".find" do
    context "given the id" do
      it "finds the saved instance" do
        saved_model = FooBarModel.new.save
        expect(FooBarModel.find(saved_model.id)).to eq(saved_model)
      end

      it "finds the updated instance" do
        updated_model = FooBarModel.new.save.save
        expect(FooBarModel.find(updated_model.id)).to eq(updated_model)
      end

      it "finds the saved instance" do
        saved_model = NotNilModel.new(val: "Val").save
        expect(NotNilModel.find(saved_model.id)).to eq(saved_model)
      end

      it "raises an error" do
        expect { NotNilModel.find(999999) }.to raise_error(Ktistec::Model::NotFound)
      end
    end

    context "given properties" do
      it "finds the saved instance" do
        saved_model = FooBarModel.new(foo: "Foo", bar: "Bar").save
        expect(FooBarModel.find(foo: "Foo", bar: "Bar")).to eq(saved_model)
      end

      it "finds the saved instance" do
        saved_model = FooBarModel.new(foo: "Foo", bar: "Bar").save
        expect(FooBarModel.find({"foo" => "Foo", "bar" => "Bar"})).to eq(saved_model)
      end

      it "finds the updated instance" do
        updated_model = FooBarModel.new(foo: "Foo", bar: "Bar").save.assign(foo: "Bar").save
        expect(FooBarModel.find(foo: "Bar", bar: "Bar")).to eq(updated_model)
      end

      it "finds the updated instance" do
        updated_model = FooBarModel.new(foo: "Foo", bar: "Bar").save.assign(foo: "Bar").save
        expect(FooBarModel.find({"foo" => "Bar", "bar" => "Bar"})).to eq(updated_model)
      end

      it "finds the saved instance" do
        saved_model = NotNilModel.new(val: "Val").save
        expect(NotNilModel.find(val: "Val")).to eq(saved_model)
      end

      it "finds the saved instance" do
        saved_model = NotNilModel.new({"val" => "Val"}).save
        expect(NotNilModel.find({"val" => "Val"})).to eq(saved_model)
      end

      it "raises an error" do
        expect { NotNilModel.find(val: "Baz") }.to raise_error(Ktistec::Model::NotFound)
      end
    end

    context "given associations" do
      let!(not_nil_model) { NotNilModel.new(val: "Val").save }
      let!(foo_bar_model) { FooBarModel.new(not_nil: not_nil_model).save }

      it "finds the saved instance using the foreign key" do
        expect(FooBarModel.find(not_nil_model_id: not_nil_model.id)).to eq(foo_bar_model)
      end

      it "finds the saved instance using the foreign key" do
        expect(FooBarModel.find({"not_nil_model_id" => not_nil_model.id})).to eq(foo_bar_model)
      end

      it "finds the saved instance using the association" do
        expect(FooBarModel.find(not_nil: not_nil_model)).to eq(foo_bar_model)
      end

      it "finds the saved instance using the association" do
        expect(FooBarModel.find({"not_nil" => not_nil_model})).to eq(foo_bar_model)
      end
    end

    context "when instantiating an abstract model" do
      before_each do
        Ktistec.database.exec <<-SQL
          INSERT INTO models (id) VALUES (9999)
        SQL
      end

      it "raises an error" do
        expect { AbstractModel.find(9999_i64) }
          .to raise_error(Ktistec::Model::TypeError, /cannot instantiate abstract model/)
      end
    end
  end

  describe ".find?" do
    it "returns nil" do
      expect { NotNilModel.find?(999999) }.to be_nil
    end

    it "returns nil" do
      expect { NotNilModel.find?(val: "Baz") }.to be_nil
    end

    it "returns nil" do
      expect { NotNilModel.find?({"val" => "Baz"}) }.to be_nil
    end

    context "given a deleted instance" do
      let!(deleted_model) { FooBarModel.new(bar: "Bar").save.delete! }

      it "excludes the deleted instance" do
        expect(FooBarModel.find?(bar: "Bar")).to be_nil
      end

      it "excludes the deleted instance" do
        expect(FooBarModel.find?({"bar" => "Bar"})).to be_nil
      end

      it "includes the deleted instance" do
        expect(FooBarModel.find?(bar: "Bar", include_deleted: true)).to eq(deleted_model)
      end

      it "includes the deleted instance" do
        expect(FooBarModel.find?({"bar" => "Bar"}, include_deleted: true)).to eq(deleted_model)
      end
    end
  end

  describe ".find_or_new" do
    it "creates a new instance" do
      expect(FooBarModel.find_or_new(foo: "Foo", bar: "Bar").new_record?).to be_true
    end

    it "creates a new instance" do
      expect(FooBarModel.find_or_new({"foo" => "Foo", "bar" => "Bar"}).new_record?).to be_true
    end

    context "given an existing instance" do
      let!(saved_model) { FooBarModel.new(foo: "Foo", bar: "Bar").save }

      it "finds the saved instance" do
        expect(FooBarModel.find_or_new(foo: "Foo", bar: "Bar")).to eq(saved_model)
      end

      it "finds the saved instance" do
        expect(FooBarModel.find_or_new({"foo" => "Foo", "bar" => "Bar"})).to eq(saved_model)
      end
    end
  end

  describe ".find_or_create" do
    it "creates a new instance" do
      expect(NotNilModel.find_or_create(key: "Key", val: "Val").new_record?).to be_false
    end

    it "creates a new instance" do
      expect(NotNilModel.find_or_create({"key" => "Key", "val" => "Val"}).new_record?).to be_false
    end

    context "given an existing instance" do
      let!(saved_model) { NotNilModel.new(key: "Key", val: "Val").save }

      it "finds the saved instance" do
        expect(NotNilModel.find_or_create(key: "Key", val: "Val")).to eq(saved_model)
      end

      it "finds the saved instance" do
        expect(NotNilModel.find_or_create({"key" => "Key", "val" => "Val"})).to eq(saved_model)
      end
    end
  end

  describe ".where" do
    context "given properties" do
      it "returns the saved instances" do
        saved_model = FooBarModel.new(foo: "Foo", bar: "Bar").save
        expect(FooBarModel.where(foo: "Foo", bar: "Bar")).to eq([saved_model])
      end

      it "returns the saved instances" do
        saved_model = FooBarModel.new(foo: "Foo", bar: "Bar").save
        expect(FooBarModel.where({"foo" => "Foo", "bar" => "Bar"})).to eq([saved_model])
      end

      it "returns the saved instances" do
        saved_model = FooBarModel.new(foo: "Foo", bar: "Bar").save
        expect(FooBarModel.where("foo = ? and bar = ?", "Foo", "Bar")).to eq([saved_model])
      end

      it "returns the updated instances" do
        updated_model = FooBarModel.new(foo: "Foo", bar: "Bar").save.assign(foo: "Bar").save
        expect(FooBarModel.where(foo: "Bar")).to eq([updated_model])
      end

      it "returns the updated instances" do
        updated_model = FooBarModel.new(foo: "Foo", bar: "Bar").save.assign(foo: "Bar").save
        expect(FooBarModel.where({"foo" => "Bar"})).to eq([updated_model])
      end

      it "returns the updated instances" do
        updated_model = FooBarModel.new(foo: "Foo", bar: "Bar").save.assign(foo: "Bar").save
        expect(FooBarModel.where("foo = ?", "Bar")).to eq([updated_model])
      end

      it "returns the saved instances" do
        saved_model = NotNilModel.new(val: "Val").save
        expect(NotNilModel.where(val: "Val")).to eq([saved_model])
      end

      it "returns the saved instances" do
        saved_model = NotNilModel.new(val: "Val").save
        expect(NotNilModel.where({"val" => "Val"})).to eq([saved_model])
      end

      it "returns the saved instances" do
        saved_model = NotNilModel.new(val: "Val").save
        expect(NotNilModel.where("val = ?", "Val")).to eq([saved_model])
      end

      it "returns an empty collection" do
        expect(FooBarModel.where(foo: "Foo", bar: "Bar")).to be_empty
      end

      it "returns an empty collection" do
        expect(FooBarModel.where("foo = ? and bar = ?", "Foo", "Bar")).to be_empty
      end

      it "returns an empty collection" do
        expect(NotNilModel.where(val: "Val")).to be_empty
      end

      it "returns an empty collection" do
        expect(NotNilModel.where("val = ?", "Val")).to be_empty
      end
    end

    context "given associations" do
      let!(not_nil_model) { NotNilModel.new(val: "Val").save }
      let!(foo_bar_model) { FooBarModel.new(not_nil: not_nil_model).save }

      it "returns the saved instances using the foreign key" do
        expect(FooBarModel.where(not_nil_model_id: not_nil_model.id)).to eq([foo_bar_model])
      end

      it "returns the saved instances using the foreign key" do
        expect(FooBarModel.where({"not_nil_model_id" => not_nil_model.id})).to eq([foo_bar_model])
      end

      it "returns the saved instances using the association" do
        expect(FooBarModel.where(not_nil: not_nil_model)).to eq([foo_bar_model])
      end

      it "returns the saved instances using the association" do
        expect(FooBarModel.where({"not_nil" => not_nil_model})).to eq([foo_bar_model])
      end
    end

    context "given a deleted instance" do
      let!(deleted_model) { FooBarModel.new(bar: "Bar").save.delete! }

      it "excludes the deleted instance" do
        expect(FooBarModel.where(bar: "Bar")).to be_empty
      end

      it "excludes the deleted instance" do
        expect(FooBarModel.where({"bar" => "Bar"})).to be_empty
      end

      it "includes the deleted instance" do
        expect(FooBarModel.where(bar: "Bar", include_deleted: true)).to eq([deleted_model])
      end

      it "includes the deleted instance" do
        expect(FooBarModel.where({"bar" => "Bar"}, include_deleted: true)).to eq([deleted_model])
      end
    end
  end

  describe ".scalar" do
    let!(saved_model) { NotNilModel.new(val: "Val").save }

    it "returns the count of saved instances" do
      expect(NotNilModel.scalar("SELECT count(*) FROM #{NotNilModel.table_name} WHERE val = ?", "Val")).to eq(1)
    end

    it "returns the count of saved instances" do
      expect(NotNilModel.scalar("SELECT count(*) FROM #{NotNilModel.table_name} WHERE val = ?", args: ["Val"])).to eq(1)
    end
  end

  describe ".exec" do
    let!(saved_model) { NotNilModel.new(val: "Val").save }

    it "deletes the saved instances" do
      expect { NotNilModel.exec("DELETE FROM #{NotNilModel.table_name} WHERE val = ?", "Val") }.to change { NotNilModel.count }.by(-1)
    end

    it "deletes the saved instances" do
      expect { NotNilModel.exec("DELETE FROM #{NotNilModel.table_name} WHERE val = ?", args: ["Val"]) }.to change { NotNilModel.count }.by(-1)
    end

    it "returns the count of rows affected" do
      expect(NotNilModel.exec("DELETE FROM #{NotNilModel.table_name} WHERE val = ?", "Val")).to eq(1)
    end

    it "returns the count of rows affected" do
      expect(NotNilModel.exec("DELETE FROM #{NotNilModel.table_name} WHERE val = ?", args: ["Val"])).to eq(1)
    end
  end

  describe ".sql" do
    context "given a saved instance" do
      let!(saved_model) { NotNilModel.new(val: "Val").save }

      it "returns the saved instances" do
        expect(NotNilModel.sql("SELECT #{NotNilModel.columns} FROM #{NotNilModel.table_name} WHERE val = ?", "Val")).to eq([saved_model])
      end

      it "returns the saved instances" do
        expect(NotNilModel.sql("SELECT #{NotNilModel.columns} FROM #{NotNilModel.table_name} WHERE val = ?", args: ["Val"])).to eq([saved_model])
      end
    end

    it "returns an empty collection" do
      expect(NotNilModel.sql("SELECT #{NotNilModel.columns} FROM #{NotNilModel.table_name} WHERE val = ?", "Val")).to be_empty
    end

    it "returns an empty collection" do
      expect(NotNilModel.sql("SELECT #{NotNilModel.columns} FROM #{NotNilModel.table_name} WHERE val = ?", args: ["Val"])).to be_empty
    end
  end

  describe "#serialize_graph" do
    let(foo_bar) { FooBarModel.new.save }
    let(not_nil) { NotNilModel.new(val: "Val").save }
    let(graph) do
      foo_bar.assign(not_nil: not_nil)
      not_nil.assign(foo_bar: foo_bar)
      UnionAssociationModel.new(model: foo_bar)
    end

    it "serializes the graph of models" do
      expect(graph.serialize_graph.map(&.model)).to eq([graph, foo_bar, not_nil])
    end

    it "skips associated instances" do
      expect(graph.serialize_graph(skip_associated: true).map(&.model)).to eq([graph])
    end
  end

  describe "#valid?" do
    it "performs the validations" do
      new_model = NotNilModel.new(key: "Test", val: "Test")
      expect(new_model.valid?).to be_false
      expect(new_model.errors).to eq({"instance" => ["key is equal to val"]})
    end

    it "performs the validations" do
      new_model = NotNilModel.new(key: "key", val: "val")
      expect(new_model.valid?).to be_false
      expect(new_model.errors).to eq({"key" => ["is not capitalized"], "val" => ["is not capitalized"]})
    end

    it "performs the validations even if unchanged if called directly" do
      new_model = NotNilModel.new(id: 9999_i64, key: "key", val: "val").tap(&.clear_changed!)
      expect(new_model.valid?).to be_false
      expect(new_model.errors).to eq({"key" => ["is not capitalized"], "val" => ["is not capitalized"]})
    end

    it "passes the validations" do
      new_model = NotNilModel.new(key: "Key", val: "Val")
      expect(new_model.valid?).to be_true
      expect(new_model.errors).to be_empty
    end

    it "validates the associated instance" do
      not_nil_model = NotNilModel.new(val: "")
      foo_bar_model = FooBarModel.new(not_nil_model: not_nil_model)
      expect(foo_bar_model.valid?).to be_false
      expect(not_nil_model.errors).to eq({"val" => ["is not capitalized"]})
      expect(foo_bar_model.errors).to eq({"not_nil_model.val" => ["is not capitalized"]})
    end

    it "validates the associated instance" do
      foo_bar_model = FooBarModel.new(foo: "Quux", bar: "Quux")
      not_nil_model = NotNilModel.new(val: "Val", foo_bar_models: [foo_bar_model])
      expect(not_nil_model.valid?).to be_false
      expect(foo_bar_model.errors).to eq({"instance" => ["foo or bar is quux"]})
      expect(not_nil_model.errors).to eq({"foo_bar_models.0.instance" => ["foo or bar is quux"]})
    end

    it "does not validate the associated instance" do
      not_nil_model = NotNilModel.new(val: "")
      foo_bar_model = FooBarModel.new(not_nil_model: not_nil_model)
      expect(foo_bar_model.valid?(skip_associated: true)).to be_true
      expect(not_nil_model.errors).to be_empty
      expect(foo_bar_model.errors).to be_empty
    end

    it "does not validate the associated instance if it's unchanged" do
      not_nil_model = NotNilModel.new(id: 9999_i64, val: "").tap(&.clear_changed!)
      foo_bar_model = FooBarModel.new(not_nil_model: not_nil_model)
      expect(foo_bar_model.valid?).to be_true
      expect(not_nil_model.errors).to be_empty
      expect(foo_bar_model.errors).to be_empty
    end

    context "before validate lifecycle callback" do
      class AllCapsModel < NotNilModel
        @@table_name = "not_nil_models"

        getter before_validate_called = false

        def before_validate
          @before_validate_called = true
        end
      end

      it "runs the callback" do
        all_caps_model = AllCapsModel.new(key: "key", val: "val")
        expect { all_caps_model.valid? }.to change { all_caps_model.before_validate_called }.to(true)
      end

      it "runs the callback even if unchanged if called directly" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "key", val: "val").tap(&.clear_changed!)
        expect { all_caps_model.valid? }.to change { all_caps_model.before_validate_called }.to(true)
      end

      it "runs the callback on associated instance" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "key", val: "val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).valid? }.to change { all_caps_model.before_validate_called }.to(true)
      end

      it "does not run the callback on associated instance if it's unchanged" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "key", val: "val").tap(&.clear_changed!)
        expect { FooBarModel.new(not_nil_model: all_caps_model).valid? }.not_to change { all_caps_model.before_validate_called }
      end
    end

    context "after validate lifecycle callback" do
      class AllCapsModel < NotNilModel
        @@table_name = "not_nil_models"

        getter after_validate_called = false

        def after_validate
          @after_validate_called = true
        end
      end

      it "runs the callback" do
        all_caps_model = AllCapsModel.new(key: "key", val: "val")
        expect { all_caps_model.valid? }.to change { all_caps_model.after_validate_called }.to(true)
      end

      it "runs the callback even if unchanged if called directly" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "key", val: "val").tap(&.clear_changed!)
        expect { all_caps_model.valid? }.to change { all_caps_model.after_validate_called }.to(true)
      end

      it "runs the callback on associated instance" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "key", val: "val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).valid? }.to change { all_caps_model.after_validate_called }.to(true)
      end

      it "does not run the callback on associated instance if it's unchanged" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "key", val: "val").tap(&.clear_changed!)
        expect { FooBarModel.new(not_nil_model: all_caps_model).valid? }.not_to change { all_caps_model.after_validate_called }
      end
    end
  end

  describe "#save" do
    context "new instance" do
      it "saves a new instance" do
        new_model = FooBarModel.new
        expect { new_model.save }.to change { FooBarModel.count }.by(1)
      end

      it "assigns an id" do
        new_model = FooBarModel.new
        expect { new_model.save }.to change { new_model.id }
      end

      it "saves a new instance with an assigned id" do
        new_model = FooBarModel.new(id: 9999_i64)
        expect { new_model.save }.to change { FooBarModel.count }.by(1)
      end

      it "saves a new instance even if unchanged if saved directly" do
        new_model = FooBarModel.new(id: 9999_i64, foo: "Foo", bar: "Bar").tap(&.clear_changed!)
        expect(new_model.changed?).to be_false
        expect { new_model.save }.to change { FooBarModel.find?(foo: "Foo", bar: "Bar") }
      end

      it "raises a validation exception" do
        new_model = NotNilModel.new(val: "")
        expect { new_model.save }.to raise_error(Ktistec::Model::Invalid)
        expect(new_model.errors).to have_key("val")
      end

      it "doesn't raise a validation exception" do
        new_model = NotNilModel.new(val: "")
        expect { new_model.save(skip_validation: true) }.not_to raise_error
        expect(new_model.errors).to be_empty
      end

      it "saves the properties" do
        saved_model = FooBarModel.new(foo: "Foo", bar: "Bar").save
        expect(FooBarModel.find(saved_model.id).foo).to eq("Foo")
        expect(FooBarModel.find(saved_model.id).bar).to eq("Bar")
      end

      it "saves the properties" do
        saved_model = NotNilModel.new(val: "Val").save
        expect(NotNilModel.find(saved_model.id).val).to eq("Val")
      end

      it "saves the associated instance" do
        another_model = AnotherModel.new(val: "Val")
        expect { DerivedModel.new(not_nil_model: another_model).save }.to change { AnotherModel.count }
      end

      it "doesn't save the associated instance" do
        another_model = AnotherModel.new(val: "Val")
        expect { DerivedModel.new(not_nil_model: another_model).save(skip_associated: true) }.not_to change { AnotherModel.count }
      end

      it "doesn't save the associated instance if it's unchanged" do
        another_model = AnotherModel.new(id: 9999_i64, val: "Val").tap(&.clear_changed!)
        expect(another_model.changed?).to be_false
        expect { DerivedModel.new(not_nil_model: another_model).save }.not_to change { AnotherModel.count }
      end

      it "doesn't save the instance" do
        derived_model = DerivedModel.new(bar: "Bar", not_nil_model: AnotherModel.new(val: ""))
        expect { derived_model.save rescue nil }.not_to change { DerivedModel.count(bar: "Bar") }
      end
    end

    context "existing instance" do
      it "does not save a new instance" do
        saved_model = FooBarModel.new.save
        expect { saved_model.save }.not_to change { FooBarModel.count }
      end

      it "does not assign an id" do
        saved_model = FooBarModel.new.save
        expect { saved_model.save }.not_to change { saved_model.id }
      end

      it "does not save a new instance with an assigned id" do
        saved_model = FooBarModel.new(id: 9999_i64).save
        expect { saved_model.save }.not_to change { FooBarModel.count }
      end

      it "updates the instance even if unchanged if saved directly" do
        saved_model = FooBarModel.new.save.assign(foo: "Foo", bar: "Bar").tap(&.clear_changed!)
        expect(saved_model.changed?).to be_false
        expect { saved_model.save }.to change { FooBarModel.find?(foo: "Foo", bar: "Bar") }
      end

      it "raises a validation exception" do
        new_model = NotNilModel.new(val: "Val").save
        expect { new_model.assign(val: "").save }.to raise_error(Ktistec::Model::Invalid)
        expect(new_model.errors).to have_key("val")
      end

      it "doesn't raise a validation exception" do
        new_model = NotNilModel.new(val: "Val").save
        expect { new_model.assign(val: "").save(skip_validation: true) }.not_to raise_error
        expect(new_model.errors).to be_empty
      end

      it "updates the properties" do
        updated_model = FooBarModel.new(foo: "Foo", bar: "Bar").save.assign(foo: "Bar").save
        expect(FooBarModel.find(updated_model.id).foo).to eq("Bar")
        expect(FooBarModel.find(updated_model.id).bar).to eq("Bar")
      end

      it "updates the properties" do
        updated_model = NotNilModel.new(val: "Val").save.assign(val: "Baz").save
        expect(NotNilModel.find(updated_model.id).val).to eq("Baz")
      end

      it "saves the associated instance" do
        another_model = AnotherModel.new(val: "Val")
        expect { DerivedModel.new.save.assign(not_nil_model: another_model).save }.to change { AnotherModel.count }
      end

      it "doesn't save the associated instance" do
        another_model = AnotherModel.new(val: "Val")
        expect { DerivedModel.new.save.assign(not_nil_model: another_model).save(skip_associated: true) }.not_to change { AnotherModel.count }
      end

      it "doesn't save the associated instance if it's unchanged" do
        another_model = AnotherModel.new(id: 9999_i64, val: "Val").tap(&.clear_changed!)
        expect(another_model.changed?).to be_false
        expect { DerivedModel.new.save.assign(not_nil_model: another_model).save }.not_to change { AnotherModel.count }
      end

      it "doesn't save the instance" do
        derived_model = DerivedModel.new.save.assign(bar: "Bar", not_nil_model: AnotherModel.new(val: ""))
        expect { derived_model.save rescue nil }.not_to change { DerivedModel.count(bar: "Bar") }
      end
    end

    class AllCapsModel < NotNilModel
      @@table_name = "not_nil_models"

      macro def_callback(name)
        getter {{"before_#{name.id}_called".id}} = false

        def before_{{name.id}}
          @before_{{name.id}}_called = true
        end

        getter {{"after_#{name.id}_called".id}} = false

        def after_{{name.id}}
          @after_{{name.id}}_called = true
        end
      end

      def_callback :create
      def_callback :update
      def_callback :save
    end

    context "before create lifecycle callback" do
      it "runs the callback if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { all_caps_model.save }.to change { all_caps_model.before_create_called }.to(true)
      end

      it "does not run the callback if not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { all_caps_model.save }.not_to change { all_caps_model.before_create_called }.from(false)
      end

      it "runs the callback on associated instance if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.to change { all_caps_model.before_create_called }.to(true)
      end

      it "does not run the callback on associated instance if it's not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.not_to change { all_caps_model.before_create_called }.from(false)
      end
    end

    context "after create lifecycle callback" do
      it "runs the callback if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { all_caps_model.save }.to change { all_caps_model.after_create_called }.to(true)
      end

      it "does not run the callback if not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { all_caps_model.save }.not_to change { all_caps_model.after_create_called }.from(false)
      end

      it "runs the callback on associated instance if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.to change { all_caps_model.after_create_called }.to(true)
      end

      it "does not run the callback on associated instance if it's not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.not_to change { all_caps_model.after_create_called }.from(false)
      end
    end

    context "before update lifecycle callback" do
      it "does not run the callback if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { all_caps_model.save }.not_to change { all_caps_model.before_update_called }.from(false)
      end

      it "runs the callback if not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { all_caps_model.save }.to change { all_caps_model.before_update_called }.to(true)
      end

      it "does not run the callback on associated instance if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.not_to change { all_caps_model.before_update_called }.from(false)
      end

      it "runs the callback on associated instance if not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.to change { all_caps_model.before_update_called }.to(true)
      end
    end

    context "after update lifecycle callback" do
      it "does not run the callback if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { all_caps_model.save }.not_to change { all_caps_model.after_update_called }.from(false)
      end

      it "runs the callback if not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { all_caps_model.save }.to change { all_caps_model.after_update_called }.to(true)
      end

      it "does not run the callback on associated instance if a new record" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.not_to change { all_caps_model.after_update_called }.from(false)
      end

      it "runs the callback on associated instance if not a new record" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.to change { all_caps_model.after_update_called }.to(true)
      end
    end

    context "before save lifecycle callback" do
      it "runs the callback" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { all_caps_model.save }.to change { all_caps_model.before_save_called }.to(true)
      end

      it "runs the callback even if unchanged if called directly" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val").tap(&.clear_changed!)
        expect { all_caps_model.save }.to change { all_caps_model.before_save_called }.to(true)
      end

      it "runs the callback on associated instance" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.to change { all_caps_model.before_save_called }.to(true)
      end

      it "does not run the callback on associated instance if it's unchanged" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val").tap(&.clear_changed!)
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.not_to change { all_caps_model.before_save_called }
      end
    end

    context "after save lifecycle callback" do
      it "runs the callback" do
        all_caps_model = AllCapsModel.new(key: "Key", val: "Val")
        expect { all_caps_model.save }.to change { all_caps_model.after_save_called }.to(true)
      end

      it "runs the callback even if unchanged if called directly" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val").tap(&.clear_changed!)
        expect { all_caps_model.save }.to change { all_caps_model.after_save_called }.to(true)
      end

      it "runs the callback on associated instance" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val")
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.to change { all_caps_model.after_save_called }.to(true)
      end

      it "does not run the callback on associated instance if it's unchanged" do
        all_caps_model = AllCapsModel.new(id: 9999_i64, key: "Key", val: "Val").tap(&.clear_changed!)
        expect { FooBarModel.new(not_nil_model: all_caps_model).save }.not_to change { all_caps_model.after_save_called }
      end
    end

    describe "before phase callbacks" do
      # records, at callback time, whether its associated parent is
      # already persisted. the before phases must precede every save.

      class BeforePhaseModel < NotNilModel
        @@table_name = "not_nil_models"

        getter parent_persisted_in_before_create : Bool? = nil
        getter parent_persisted_in_before_update : Bool? = nil

        def before_create
          @parent_persisted_in_before_create = !!FooBarModel.find?(bar: "Parent")
        end

        def before_update
          @parent_persisted_in_before_update = !!FooBarModel.find?(bar: "Parent")
        end
      end

      subject { FooBarModel.new(bar: "Parent", not_nil_model: child) }

      pre_condition { expect(FooBarModel.find?(bar: "Parent")).to be_nil }

      context "saving the child while creating its parent" do
        let(child) { BeforePhaseModel.new(val: "Child") }

        it "runs before_create before any node is saved" do
          subject.save
          expect(child.parent_persisted_in_before_create).to be_false
        end
      end

      context "updating the child while creating its parent" do
        let(child) { BeforePhaseModel.new(val: "Child").save.assign(val: "Changed") }

        it "runs before_update before any node is saved" do
          subject.save
          expect(child.parent_persisted_in_before_update).to be_false
        end
      end
    end

    describe "after phase callbacks" do
      # records, at callback time, whether its associated sibling is
      # already persisted. the after phases must follow every save.

      class AfterPhaseModel < FooBarModel
        @@table_name = "foo_bar_models"

        getter sibling_persisted_in_after_create : Bool? = nil
        getter sibling_persisted_in_after_update : Bool? = nil
        getter sibling_persisted_in_after_save : Bool? = nil

        def after_create
          @sibling_persisted_in_after_create = !!NotNilModel.find?(val: "Sibling")
        end

        def after_update
          @sibling_persisted_in_after_update = !!NotNilModel.find?(val: "Sibling")
        end

        def after_save
          @sibling_persisted_in_after_save = !!NotNilModel.find?(val: "Sibling")
        end
      end

      let(sibling) { NotNilModel.new(val: "Sibling") }

      pre_condition { expect(NotNilModel.find?(val: "Sibling")).to be_nil }

      context "saving a graph with a new associated instance" do
        subject { AfterPhaseModel.new(not_nil_model: sibling) }

        it "persists the whole graph before running after_create" do
          subject.save
          expect(subject.sibling_persisted_in_after_create).to be_true
        end

        it "persists the whole graph before running after_save" do
          subject.save
          expect(subject.sibling_persisted_in_after_save).to be_true
        end
      end

      context "updating a graph with a new associated instance" do
        subject { AfterPhaseModel.new.save }

        it "persists the whole graph before running after_update" do
          subject.assign(not_nil_model: sibling).save
          expect(subject.sibling_persisted_in_after_update).to be_true
        end
      end
    end
  end

  describe "#update_property" do
    subject { NotNilModel.new(val: "Val") }

    it "raises an error if model is unsaved" do
      expect { subject.update_property(:val, "Its") }.to raise_error(NilAssertionError)
    end

    context "given a saved instance" do
      before_each { subject.save }

      it "updates the property" do
        expect { subject.update_property(:val, "Its") }.to change { subject.val }.to("Its")
      end

      it "updates the saved property" do
        expect { subject.update_property(:val, "Its") }.to change { subject.reload!.val }.to("Its")
      end

      it "raises an error if property does not exist" do
        expect { subject.update_property(:foo, "Foo") }.to raise_error(Ktistec::Model::TypeError)
      end
    end
  end

  describe "#destroy" do
    it "destroys the persisted instance" do
      saved_model = FooBarModel.new.save
      expect { saved_model.destroy }.to change { FooBarModel.count }.by(-1)
    end

    context "before destroy lifecycle callback" do
      class DestroyedAtModel < FooBarModel
        @@table_name = "foo_bar_models"

        getter before_destroy_called = false

        def before_destroy
          @before_destroy_called = true
        end
      end

      it "runs the callback" do
        destroyed_at_model = DestroyedAtModel.new.save
        expect { destroyed_at_model.destroy }.to change { destroyed_at_model.before_destroy_called }.to(true)
      end
    end

    context "after destroy lifecycle callback" do
      class DestroyedAtModel < FooBarModel
        @@table_name = "foo_bar_models"

        getter after_destroy_called = false

        def after_destroy
          @after_destroy_called = true
        end
      end

      it "runs the callback" do
        destroyed_at_model = DestroyedAtModel.new.save
        expect { destroyed_at_model.destroy }.to change { destroyed_at_model.after_destroy_called }.to(true)
      end
    end
  end

  describe "#reload!" do
    let!(foo_bar_model) { FooBarModel.new(foo: "Foo").save }

    it "reloads the model properties from the database" do
      FooBarModel.find(foo_bar_model.id).assign(foo: "New").save
      expect(foo_bar_model.reload!.foo).to eq("New")
    end

    context "given an association" do
      let!(not_nil_model) { NotNilModel.new(val: "Val").save }

      before_each do
        foo_bar_model.assign(not_nil: not_nil_model).save
        not_nil_model.assign(foo_bar: foo_bar_model).save
        # ensure associations are loaded
        foo_bar_model.not_nil_model
        foo_bar_model.not_nil
        not_nil_model.foo_bar_models
        not_nil_model.foo_bar
      end

      it "clears the model association" do
        expect { foo_bar_model.reload! }.to change { foo_bar_model.@not_nil_model }.to(nil)
      end

      it "clears the model association" do
        expect { foo_bar_model.reload! }.to change { foo_bar_model.@not_nil }.to(nil)
      end

      it "clears the model association" do
        expect { not_nil_model.reload! }.to change { not_nil_model.@foo_bar_models }.to(nil)
      end

      it "clears the model association" do
        expect { not_nil_model.reload! }.to change { not_nil_model.@foo_bar }.to(nil)
      end
    end

    it "clears the changed status" do
      foo_bar_model.assign(foo: "New")
      expect { foo_bar_model.reload! }.to change { foo_bar_model.changed? }.to(false)
    end

    it "raises an error if not found" do
      foo_bar_model.id = 999999
      expect { foo_bar_model.reload! }.to raise_error(Ktistec::Model::NotFound)
    end

    it "raises an error if unsaved" do
      foo_bar_model.id = nil
      expect { foo_bar_model.reload! }.to raise_error(Ktistec::Model::NotFound)
    end
  end

  describe "#new_record?" do
    it "returns true if the record has not been saved" do
      expect(FooBarModel.new.new_record?).to be_true
    end

    it "returns false if the record has been saved" do
      expect(FooBarModel.new.save.new_record?).to be_false
    end
  end

  describe "#changed?" do
    let(not_nil_model) { NotNilModel.new(val: "Val") }

    it "returns true if the record is new" do
      expect(not_nil_model.changed?).to be_true
    end

    it "returns true if the record is new even if it was cleared" do
      expect(not_nil_model.tap(&.clear_changed!).changed?).to be_true
    end

    it "returns false if the record has not been changed" do
      expect(not_nil_model.save.changed?).to be_false
    end

    it "returns true if the record has been changed" do
      expect(not_nil_model.save.assign(val: "Baz").changed?).to be_true
    end

    it "returns false if the record has been cleared after it was changed" do
      expect(not_nil_model.save.assign(val: "Baz").tap(&.clear_changed!).changed?).to be_false
    end

    it "returns false if the record has been saved" do
      expect(not_nil_model.save.assign(val: "Baz").save.changed?).to be_false
    end

    it "returns false if the record has been saved" do
      expect(not_nil_model.save.tap(&.changed?).assign(val: "Baz").save.changed?).to be_false
    end

    context "given a saved record" do
      before_each { not_nil_model.save }

      it "returns false if queried" do
        expect(NotNilModel.all.any?(&.changed?)).to be_false
      end

      it "returns false if queried" do
        expect(NotNilModel.find(not_nil_model.id).changed?).to be_false
      end

      it "returns false if queried" do
        expect(NotNilModel.find(val: not_nil_model.val).changed?).to be_false
      end

      it "returns false if queried" do
        expect(NotNilModel.find({"val" => not_nil_model.val}).changed?).to be_false
      end

      it "returns false if queried" do
        expect(NotNilModel.where(val: not_nil_model.val).any?(&.changed?)).to be_false
      end

      it "returns false if queried" do
        expect(NotNilModel.where({"val" => not_nil_model.val}).any?(&.changed?)).to be_false
      end

      it "returns false if queried" do
        expect(NotNilModel.where("val = ?", not_nil_model.val).any?(&.changed?)).to be_false
      end
    end

    context "with inverse associations" do
      let(not_nil_model) { NotNilModel.new(val: "Val").save }

      pre_condition { expect(not_nil_model.changed?).to be_false }

      it "does not mark inverse record as changed" do
        expect { FooBarModel.new(not_nil_model: not_nil_model) }.not_to change { not_nil_model.changed? }
      end

      it "does not mark inverse record as changed" do
        expect { FooBarModel.new(not_nil: not_nil_model) }.not_to change { not_nil_model.changed? }
      end

      let(foo_bar_model) { FooBarModel.new.save }

      pre_condition { expect(foo_bar_model.changed?).to be_false }

      it "does not mark inverse record as changed" do
        expect { NotNilModel.new(val: "Val", foo_bar_models: [foo_bar_model]) }.not_to change { foo_bar_model.changed? }
      end

      it "does not mark inverse record as changed" do
        expect { NotNilModel.new(val: "Val", foo_bar: foo_bar_model) }.not_to change { foo_bar_model.changed? }
      end
    end

    it "returns false if the property has not been changed" do
      expect(not_nil_model.save.assign(key: "Foo").changed?(:val)).to be_false
    end

    it "returns true if the property has been changed" do
      expect(not_nil_model.save.assign(key: "Foo").changed?(:key)).to be_true
    end

    it "returns false if the property has been cleared after it was changed" do
      expect(not_nil_model.save.assign(key: "Foo").tap(&.clear_changed!(:key)).changed?(:key)).to be_false
    end

    it "returns true if the property has been changed" do
      expect(not_nil_model.save.assign(key: "Foo").tap(&.clear_changed!(:val)).changed?(:key)).to be_true
    end
  end

  describe "#to_s" do
    it "returns a string representation" do
      saved_model = FooBarModel.new
      expect(saved_model.to_s).to match(/id=/)
    end
  end

  describe "#inspect" do
    it "returns a string representation" do
      saved_model = FooBarModel.new
      expect(saved_model.inspect).to match(/id=nil/)
    end
  end

  describe "#to_json" do
    it "returns the JSON representation" do
      saved_model = FooBarModel.new
      expect(saved_model.to_json).to match(/"id":null/)
    end
  end

  describe "#to_h" do
    it "returns the hash representation" do
      saved_model = FooBarModel.new
      expect(saved_model.to_h.to_a).to contain({"id", nil})
    end
  end

  describe "#id!" do
    it "returns the id" do
      saved_model = FooBarModel.new(id: 13_i64)
      expect(saved_model.id!).to eq(13_i64)
    end

    it "raises an error" do
      saved_model = FooBarModel.new
      expect { saved_model.id! }.to raise_error(NilAssertionError)
    end
  end

  context "derived properties" do
    let(derived) { DerivedModel.new(id: 13_i64, not_nil_model_id: 17_i64) }
    let(another) { AnotherModel.new(id: 17_i64, foo_bar_model_id: 13_i64, val: "Val") }

    it "sets the aliased property" do
      expect { derived.assign(index: 1_i64) }.to change { derived.not_nil_model_id }.to(1_i64)
      expect { another.assign(index: 1_i64) }.to change { another.foo_bar_model_id }.to(1_i64)
    end

    it "gets the aliased property" do
      expect(derived.index).to eq(17_i64)
      expect(another.index).to eq(13_i64)
    end

    context "when queried via the aliased property" do
      before_each do
        derived.save
        another.save
      end

      it "returns the model" do
        expect(DerivedModel.where(index: 17_i64)).to have(derived)
        expect(AnotherModel.where(index: 13_i64)).to have(another)
      end
    end
  end

  context "associations" do
    let(foo_bar) { FooBarModel.new(id: 13_i64) }
    let(not_nil) { NotNilModel.new(id: 17_i64, val: "Val") }

    pre_condition do
      expect(foo_bar.not_nil?).to be_nil
      expect(foo_bar.not_nil_model?).to be_nil
      expect(not_nil.foo_bar?).to be_nil
      expect(not_nil.foo_bar_models).to be_empty
    end

    context "belongs_to" do
      it "assigns the associated instance" do
        (foo_bar.not_nil = not_nil) && foo_bar.save
        expect(foo_bar.not_nil).to eq(not_nil)
        expect(not_nil.foo_bar_models).to eq([foo_bar])
      end

      it "assigns the associated instance" do
        foo_bar.assign(not_nil: not_nil).save
        expect(foo_bar.not_nil).to eq(not_nil)
        expect(not_nil.foo_bar_models).to eq([foo_bar])
      end

      it "assigns the associated instance" do
        (not_nil.foo_bar = foo_bar) && not_nil.save
        expect(not_nil.foo_bar).to eq(foo_bar)
        expect(foo_bar.not_nil_model).to eq(not_nil)
      end

      it "assigns the associated instance" do
        not_nil.assign(foo_bar: foo_bar).save
        expect(not_nil.foo_bar).to eq(foo_bar)
        expect(foo_bar.not_nil_model).to eq(not_nil)
      end

      it "finds a deleted instance if explicitly specified" do
        not_nil.assign(foo_bar: foo_bar).save
        foo_bar.dup.delete!
        expect(NotNilModel.find(not_nil.id).foo_bar?(include_deleted: true)).to eq(foo_bar)
      end

      it "finds a deleted instance if explicitly specified" do
        not_nil.assign(foo_bar: foo_bar).save
        foo_bar.dup.delete!
        expect(NotNilModel.find(not_nil.id).foo_bar(include_deleted: true)).to eq(foo_bar)
      end

      it "finds an undone instance if explicitly specified" do
        not_nil.assign(foo_bar: foo_bar).save
        foo_bar.dup.undo!
        expect(NotNilModel.find(not_nil.id).foo_bar?(include_undone: true)).to eq(foo_bar)
      end

      it "finds an undone instance if explicitly specified" do
        not_nil.assign(foo_bar: foo_bar).save
        foo_bar.dup.undo!
        expect(NotNilModel.find(not_nil.id).foo_bar(include_undone: true)).to eq(foo_bar)
      end

      it "updates the foreign key when saved" do
        foo_bar.assign(not_nil: NotNilModel.new(val: "New"))
        expect { foo_bar.save }.to change { foo_bar.not_nil_model_id }
        expect(FooBarModel.find(foo_bar.id).not_nil_model_id).not_to be_nil
      end

      it "updates the foreign key when saved" do
        not_nil.assign(foo_bar: FooBarModel.new)
        expect { not_nil.save }.to change { not_nil.foo_bar_model_id }
        expect(NotNilModel.find(not_nil.id).foo_bar_model_id).not_to be_nil
      end
    end

    context "has_many" do
      it "assigns the inverse association" do
        not_nil.foo_bar_models = [foo_bar]
        expect(not_nil.foo_bar_models).to eq([foo_bar])
        expect(foo_bar.not_nil).to eq(not_nil)
      end

      it "assigns the inverse association" do
        not_nil.assign(foo_bar_models: [foo_bar])
        expect(not_nil.foo_bar_models).to eq([foo_bar])
        expect(foo_bar.not_nil).to eq(not_nil)
      end

      it "does not destroy unassociated instances on assignment" do
        new_foo_bar = FooBarModel.new
        not_nil.assign(foo_bar_models: [new_foo_bar]).save
        NotNilModel.find(not_nil.id).assign(foo_bar_models: [foo_bar]) # but don't save
        expect(NotNilModel.find(not_nil.id).foo_bar_models).to eq([new_foo_bar])
        expect(FooBarModel.count(not_nil_model_id: not_nil.id)).to eq(1)
      end

      it "destroys unassociated instances on assignment and save" do
        new_foo_bar = FooBarModel.new
        not_nil.assign(foo_bar_models: [new_foo_bar]).save
        NotNilModel.find(not_nil.id).assign(foo_bar_models: [foo_bar]).save
        expect(NotNilModel.find(not_nil.id).foo_bar_models).to eq([foo_bar])
        expect(FooBarModel.count(not_nil_model_id: not_nil.id)).to eq(1)
      end

      it "destroys the last associated instance" do
        not_nil.assign(foo_bar_models: [foo_bar]).save
        NotNilModel.find(not_nil.id).assign(foo_bar_models: [] of FooBarModel).save
        expect(NotNilModel.find(not_nil.id).foo_bar_models).to be_empty
        expect(FooBarModel.count(not_nil_model_id: not_nil.id)).to eq(0)
      end

      it "does not save through a destroyed instance" do
        not_nil.assign(foo_bar_models: [foo_bar])
        new_foo_bar_model = FooBarModel.new(not_nil_model: not_nil).save
        not_nil.destroy
        foo_bar.foo = "Changed"
        expect { new_foo_bar_model.save }.not_to change { FooBarModel.count(foo: "Changed") }
      end

      it "does not save through a deleted instance" do
        not_nil.assign(foo_bar_models: [foo_bar])
        new_foo_bar_model = FooBarModel.new(not_nil_model: not_nil).save
        not_nil.delete!
        foo_bar.foo = "Changed"
        expect { new_foo_bar_model.save }.not_to change { FooBarModel.count(foo: "Changed") }
      end

      it "includes a deleted instance if explicitly specified" do
        not_nil.assign(foo_bar_models: [foo_bar]).save
        foo_bar.dup.delete!
        expect(NotNilModel.find(not_nil.id).foo_bar_models(include_deleted: true)).to eq([foo_bar])
      end

      it "includes an undone instance if explicitly specified" do
        not_nil.assign(foo_bar_models: [foo_bar]).save
        foo_bar.dup.undo!
        expect(NotNilModel.find(not_nil.id).foo_bar_models(include_undone: true)).to eq([foo_bar])
      end
    end

    context "has_one" do
      it "assigns the inverse association" do
        foo_bar.not_nil_model = not_nil
        expect(foo_bar.not_nil_model).to eq(not_nil)
        expect(not_nil.foo_bar).to eq(foo_bar)
      end

      it "assigns the inverse association" do
        foo_bar.assign(not_nil_model: not_nil)
        expect(foo_bar.not_nil_model).to eq(not_nil)
        expect(not_nil.foo_bar).to eq(foo_bar)
      end

      it "does not destroy unassociated instances on assignment" do
        new_not_nil = NotNilModel.new(val: "New")
        foo_bar.assign(not_nil_model: new_not_nil).save
        FooBarModel.find(foo_bar.id).assign(not_nil_model: not_nil) # don't save
        expect(NotNilModel.count(foo_bar_model_id: foo_bar.id)).to eq(1)
        expect(FooBarModel.find(foo_bar.id).not_nil_model).to eq(new_not_nil)
      end

      it "destroys unassociated instances on assignment and save" do
        new_not_nil = NotNilModel.new(val: "New")
        foo_bar.assign(not_nil_model: new_not_nil).save
        FooBarModel.find(foo_bar.id).assign(not_nil_model: not_nil).save
        expect(NotNilModel.count(foo_bar_model_id: foo_bar.id)).to eq(1)
        expect(FooBarModel.find(foo_bar.id).not_nil_model).to eq(not_nil)
      end

      it "does not save through a destroyed instance" do
        foo_bar.assign(not_nil: not_nil)
        new_not_nil_model = NotNilModel.new(val: "Val", foo_bar: foo_bar).save
        foo_bar.destroy
        not_nil.key = "Changed"
        expect { new_not_nil_model.save }.not_to change { NotNilModel.count(key: "Changed") }
      end

      it "does not save through a deleted instance" do
        foo_bar.assign(not_nil: not_nil)
        new_not_nil_model = NotNilModel.new(val: "Val", foo_bar: foo_bar).save
        foo_bar.delete!
        not_nil.key = "Changed"
        expect { new_not_nil_model.save }.not_to change { NotNilModel.count(key: "Changed") }
      end

      it "finds a deleted instance if explicitly specified" do
        foo_bar.assign(not_nil_model: not_nil).save
        not_nil.dup.delete!
        expect(FooBarModel.find(foo_bar.id).not_nil_model?(include_deleted: true)).to eq(not_nil)
      end

      it "finds a deleted instance if explicitly specified" do
        foo_bar.assign(not_nil_model: not_nil).save
        not_nil.dup.delete!
        expect(FooBarModel.find(foo_bar.id).not_nil_model(include_deleted: true)).to eq(not_nil)
      end

      it "finds an undone instance if explicitly specified" do
        foo_bar.assign(not_nil_model: not_nil).save
        not_nil.dup.undo!
        expect(FooBarModel.find(foo_bar.id).not_nil_model?(include_undone: true)).to eq(not_nil)
      end

      it "finds an undone instance if explicitly specified" do
        foo_bar.assign(not_nil_model: not_nil).save
        not_nil.dup.undo!
        expect(FooBarModel.find(foo_bar.id).not_nil_model(include_undone: true)).to eq(not_nil)
      end
    end

    let(union) { UnionAssociationModel.new(model_id: 999999_i64) }

    it "returns the correct instance" do
      not_nil.save
      expect(union.assign(model_id: not_nil.id).model).to eq(not_nil)
    end

    it "returns the correct instance" do
      foo_bar.save
      expect(union.assign(model_id: foo_bar.id).model).to eq(foo_bar)
    end

    it "returns nil" do
      (foo_bar.not_nil_model_id = 999999) && foo_bar.save
      expect(foo_bar.not_nil_model?).to be_nil
      expect(not_nil.foo_bar_models).to be_empty
    end

    it "returns nil" do
      (not_nil.foo_bar_model_id = 999999) && not_nil.save
      expect(not_nil.foo_bar?).to be_nil
      expect(foo_bar.not_nil?).to be_nil
    end
  end

  context "given a belongs_to association that is the inverse of a has_many association" do
    let(not_nil) { NotNilModel.new(val: "Val").save }

    let!(existing) { FooBarModel.new(not_nil_model_id: not_nil.id).save }

    context "given a new instance" do
      let!(foo_bar) { FooBarModel.new(not_nil: not_nil) }

      it "does not automatically load the inverse association" do
        expect(not_nil.@foo_bar_models).to be_nil
      end

      it "does not automatically add the instance to the inverse association" do
        expect(not_nil.foo_bar_models).to contain_exactly(existing)
      end
    end

    context "and the collection is loaded" do
      before_each { not_nil.foo_bar_models }

      let!(foo_bar) { FooBarModel.new(not_nil: not_nil) }

      it "appends the instance to the collection" do
        expect(not_nil.foo_bar_models).to contain_exactly(existing, foo_bar)
      end
    end

    context "and the parent is a new record" do
      let(not_nil) { NotNilModel.new(val: "Val") }

      let!(foo_bar) { FooBarModel.new(not_nil: not_nil) }

      it "adds the instance to the collection" do
        expect(not_nil.@foo_bar_models).to eq([foo_bar])
      end

      it "assigns the foreign key when the parent is saved" do
        expect { not_nil.save }.to change { foo_bar.not_nil_model_id }.from(nil)
      end

      it "saves the instance when the parent is saved" do
        expect { not_nil.save }.to change { FooBarModel.count }.by(1)
      end
    end
  end
end

Spectator.describe Ktistec::Model::Internal do
  describe ".to_sentence" do
    it "converts the type to a string" do
      expect(described_class.to_sentence(String)).to eq("String")
    end

    it "converts the type to a string" do
      expect(described_class.to_sentence(Array(String))).to eq("Array(String)")
    end

    it "converts the types to a string" do
      expect(described_class.to_sentence(String | Nil)).to match(/^\w+ or \w+$/)
    end

    it "converts the types to a string" do
      expect(described_class.to_sentence(String | Float64 | Int32 | Nil)).to match(/^\w+, \w+, \w+ or \w+$/)
    end
  end
end
