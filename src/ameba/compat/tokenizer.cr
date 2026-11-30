require "ameba"

# NOTE: Ameba 1.6 calls `Crystal::Lexer#next_string_array_token`,
# which Crystal 1.21 removed. Crystal 1.21+ lexes string arrays with
# `next_string_token` and yields whitespace as `SPACE` tokens, which
# the older lexer skipped. This backports the fix in Ameba 1.7.0
# (crystal-ameba/ameba@4057e0c5e). Remove this file when Ameba is
# upgraded to 1.7+.
#
module Ameba
  class Tokenizer
    private def run_array_state(lexer, token, &block : Crystal::Token -> _)
      loop do
        if lexer.responds_to?(:next_string_array_token)
          lexer.next_string_array_token
        else
          lexer.next_string_token(token.delimiter_state)
        end
        block.call token unless token.type.space?
        case token.type
        when .string_array_end?, .eof?
          break
        end
      end
    end
  end
end
