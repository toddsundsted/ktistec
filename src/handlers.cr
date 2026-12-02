require "./framework/handlers/auth"
require "./framework/handlers/csrf"
require "./framework/handlers/exceptions"
require "./framework/handlers/limits"
require "./framework/handlers/method"
require "./framework/handlers/rewrite"
require "./handlers/canonical"
require "./handlers/upload_headers"

use Ktistec::Exceptions.new
use Ktistec::Limits.new
use Ktistec::CSRF.new(allowed_routes: Ktistec::CSRF_ALLOWED_ROUTES)
use Ktistec::Method.new
use Ktistec::Rewrite.new
use Ktistec::Handler::Canonical.new
use Ktistec::Handler::UploadHeaders.new
use Ktistec::Auth.new
