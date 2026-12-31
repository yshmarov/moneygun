# frozen_string_literal: true

# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo", to: "turbo.min.js", preload: true
pin "@hotwired/stimulus", to: "@hotwired--stimulus.js" # @3.2.2
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
pin_all_from "app/javascript/helpers", under: "helpers"
pin "turbo_power" # @0.7.1
pin "autonumeric", to: "https://ga.jspm.io/npm:autonumeric@4.6.0/dist/autoNumeric.min.js", preload: false
# Self-contained bundle (transitive dependencies inlined), so only @floating-ui/dom needs a pin.
pin "@floating-ui/dom", to: "@floating-ui--dom.js" # @1.8.1
pin "@oddbird/popover-polyfill", to: "@oddbird--popover-polyfill.js", preload: false # @0.7.3
pin "lexxy"
pin "turbo_confirm"
pin "@rails/actiontext", to: "actiontext.esm.js"
pin "@rails/activestorage", to: "activestorage.esm.js"
pin "dropzone", to: "https://esm.sh/dropzone@6.0.0-beta.2?bundle", preload: false
