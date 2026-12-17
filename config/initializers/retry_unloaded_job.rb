# frozen_string_literal: true

require Rails.root.join("lib/retry_unloaded_job")

# On the base class, because mail, notification and file jobs come from gems.
ActiveSupport.on_load(:active_job) { prepend RetryUnloadedJob }
