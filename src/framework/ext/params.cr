require "http/params"

struct HTTP::Params
  def presence
    self if !empty?
  end
end
