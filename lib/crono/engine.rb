# frozen_string_literal: true

module Crono
  class Engine < ::Rails::Engine
    isolate_namespace Crono

    # NOTE: the Web UI stylesheet (Materialize) is loaded from a CDN in the
    # layout, so the engine ships no local assets and registers nothing for
    # precompilation. Declaring non-existent assets here used to break
    # `rails assets:precompile` on Sprockets 4 host apps.
  end
end
