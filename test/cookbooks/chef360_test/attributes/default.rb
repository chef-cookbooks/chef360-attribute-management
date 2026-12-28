# frozen_string_literal: true

# Everything below is fake test data. No credentials live in attributes: the
# mock_server recipe generates throwaway ones per node (credentials.json).
default['chef360_test']['dir'] = platform?('windows') ? 'C:/chef360-mock' : '/var/lib/chef360-mock'
default['chef360_test']['api_port'] = 18080
default['chef360_test']['node_id'] = 'c0ffee00-0000-4000-8000-000000000360'

# Values mapped by the map/put suites. Deliberately not all strings so the
# resource's stringification is exercised.
default['chef360_test']['environment'] = 'ci'
default['chef360_test']['service_port'] = 8080
default['chef360_test']['tags'] = %w(alpha beta)
