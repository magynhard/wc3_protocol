# frozen_string_literal: true

module Wc3Protocol
  # Base error class for all errors raised by Wc3Protocol.
  class Error < StandardError
  end

  # Raised when a raw Warcraft III packet cannot be parsed.
  class ParseError < Error
  end
end
