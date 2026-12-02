require "spectator"

require "../src/handlers"

Spectator.describe "the handler chain" do
  it "runs the handlers in order" do
    handlers = Kemal::Config::CUSTOM_HANDLERS.map { |(_, handler)| handler.class }
    expect(handlers).to eq([
      Ktistec::Exceptions,
      Ktistec::Limits,
      Ktistec::CSRF,
      Ktistec::Method,
      Ktistec::Rewrite,
      Ktistec::Handler::Canonical,
      Ktistec::Handler::UploadHeaders,
      Ktistec::Auth,
    ])
  end
end
