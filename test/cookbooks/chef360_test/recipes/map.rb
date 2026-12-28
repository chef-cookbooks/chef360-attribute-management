# frozen_string_literal: true

include_recipe 'chef360_test::mock_server'

require 'json'

cfg = node['chef360_test']
creds_file = "#{cfg['dir']}/credentials.json"

# Mixes Ohai ('platform_family'), node attribute paths, and non-string values
# (integer, array) that the resource must send as strings.
chef360_nm_attribute_mapping 'chef360_map' do
  chef_attrs [
    { chef_attr_name: 'platform_family', nm_attr_name: 'platform_family' },
    { chef_attr_name: "node['chef360_test']['environment']", nm_attr_name: 'environment' },
    { chef_attr_name: "node['chef360_test']['service_port']", nm_attr_name: 'service_port' },
    { chef_attr_name: "node['chef360_test']['tags']", nm_attr_name: 'tags' },
  ]
  api_url "http://127.0.0.1:#{cfg['api_port']}"
  # Generated per node by chef360_test::mock_server; read at converge time.
  access_key lazy { JSON.parse(::File.read(creds_file))['access_key'] }
  secret_key lazy { JSON.parse(::File.read(creds_file))['secret_key'] }
  http_method :patch
  node_guid_path "#{cfg['dir']}/node_guid"
  action :map
end
