# frozen_string_literal: true

include_recipe 'chef360_test::mock_server'

require 'json'

cfg = node['chef360_test']
creds_file = "#{cfg['dir']}/credentials.json"

# 'chef360_remove' is seeded server-side by the mock API (see mock_server.rb).
chef360_nm_attribute_mapping 'chef360_remove' do
  api_url "http://127.0.0.1:#{cfg['api_port']}"
  # Generated per node by chef360_test::mock_server; read at converge time.
  access_key lazy { JSON.parse(::File.read(creds_file))['access_key'] }
  secret_key lazy { JSON.parse(::File.read(creds_file))['secret_key'] }
  node_guid_path "#{cfg['dir']}/node_guid"
  action :remove
end
