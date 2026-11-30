require "spectator"
require "ameba"

require "../../../src/ameba/compat/tokenizer"

Spectator.describe Ameba::Tokenizer do
  def tokens(code)
    result = [] of String
    described_class.new(Ameba::Source.new(code, "src/example.cr")).run do |token|
      result << "#{token.type}:#{token.value.inspect}@#{token.line_number}:#{token.column_number}"
    end
    result
  end

  it "tokenizes a symbol array" do
    expect(tokens("%i[a b]")).to eq([
      %(SYMBOL_ARRAY_START:nil@1:1),
      %(STRING:"a"@1:4),
      %(STRING:"b"@1:6),
      %(STRING_ARRAY_END:nil@1:7),
      %(EOF:nil@1:8),
    ])
  end

  it "tokenizes a string array" do
    expect(tokens("%w(foo  bar\n  baz)")).to eq([
      %(STRING_ARRAY_START:nil@1:1),
      %(STRING:"foo"@1:4),
      %(STRING:"bar"@1:9),
      %(STRING:"baz"@2:3),
      %(STRING_ARRAY_END:nil@2:6),
      %(EOF:nil@2:7),
    ])
  end

  it "resumes tokenizing after a string array" do
    expect(tokens("x = %w(a b) # comment")).to eq([
      %(IDENT:"x"@1:1),
      %(SPACE:" "@1:2),
      %(=:nil@1:3),
      %(SPACE:" "@1:4),
      %(STRING_ARRAY_START:nil@1:5),
      %(STRING:"a"@1:8),
      %(STRING:"b"@1:10),
      %(STRING_ARRAY_END:nil@1:11),
      %(SPACE:" "@1:12),
      %(COMMENT:"# comment"@1:13),
      %(EOF:nil@1:13),
    ])
  end
end
