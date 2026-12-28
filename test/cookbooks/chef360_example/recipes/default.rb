# frozen_string_literal: true

# Example usage of the `chef360_nm_attribute_mapping` resource from chef360-attribute-management.
#
# The Chef 360 API access key and secret key are read from an encrypted Chef
# Vault item at converge time. Never store them in attributes, a policyfile or
# source control. Create the item once, for example:
#   knife vault create chef360 api_credentials \
#     '{"api_url":"<TENANT_URL>","access_key":"<ACCESS_KEY>","secret_key":"<SECRET_KEY>"}' -S 'name:*' -A <admin>
# See documentation/chef360_nm_attribute_mapping.md ("Getting an API access key and secret key").
creds = chef_vault_item('chef360', 'api_credentials')

attrs_to_map = [
  { chef_attr_name: 'platform', nm_attr_name: 'platform_name' },
  { chef_attr_name: 'hostname', nm_attr_name: 'host_name' },
  { chef_attr_name: "node['policy_name']", nm_attr_name: 'policy_name' },
  { chef_attr_name: "node['policy_group']", nm_attr_name: 'policy_group' },
  { chef_attr_name: 'memory/swap/total', nm_attr_name: 'memoryfree' },
]

chef360_nm_attribute_mapping 'progress' do
  nm_namespace 'Progress_chef'
  chef_attrs attrs_to_map
  # The URL of your Chef 360 tenant, e.g. https://chef360.example.com
  api_url creds['api_url']
  access_key creds['access_key']
  secret_key creds['secret_key']
  http_method :put # :patch or :put, depending on your requirement
  action :map
end
