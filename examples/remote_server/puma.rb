# frozen_string_literal: true

workers 0
threads 1, 5
environment "development"
first_data_timeout(-1)

# Bind to all interfaces so both 127.0.0.1 and localhost work
# You can change to "tcp://127.0.0.1:8300" for more restrictive binding
bind "tcp://0.0.0.0:8300"

# Disable request logging to avoid errors with hijacked requests
# log_requests
