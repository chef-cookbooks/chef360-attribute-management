# Migrating from 1.x to 2.0.0

Version 2.0.0 rewrites the 1.x `mapping` resource and renames it to `chef360_nm_attribute_mapping`. `nm_namespace`, `chef_attrs`, `nm_attr_name` and `http_method` keep their names. Most of the other breaks are in what the resource sends and how it authenticates. Read all of them before you upgrade.

## Summary

| Area | 1.x | 2.0.0 |
| --- | --- | --- |
| Resource name | `mapping` | `chef360_nm_attribute_mapping` (no alias for `mapping`) |
| Authentication | OAuth-style token exchange (`/platform/user-accounts/v1/user/api-token/login`, then `/jwt`), `Authorization: Bearer` | `api-key` and `api-secret` headers on every request |
| TLS | `VERIFY_NONE` by default | `ssl_verify true` (verifies) by default |
| `api_url`, `access_key`, `secret_key` | Default to `node['api_url']`, `node['access_key']`, `node['secret_key']` | Required. No defaults from node attributes |
| Value types | Sent as given (numbers, arrays, hashes) | Always sent as strings |
| Ohai data | Re-ran Ohai inside the resource (`Ohai::System.new.all_plugins`) | Reads node attributes already on the node |
| Writes | PATCH or PUT on every run | GET first; writes only when the namespace differs |
| Remove | Not available | `:remove` action deletes the namespace |
| Node attributes written | `node.default['courier']['node_id']`, `node.run_state['mapping_json']` | Removed |
| Helper library | `libraries/api_token_helper.rb` (`Ohaiserver::ApiTokenHelperHelpers`) | Removed |
| `chef_version` | `>= 16.0` | `>= 17.0` |
| Platforms | Declared no `supports` lines | Declared in `metadata.rb` (see below) |

## Breaking changes

### 1. Authentication: token exchange removed

1.x exchanged the access and secret keys for a JWT before every converge, then sent the token as a Bearer header.

Before (1.x):

```ruby
# libraries/api_token_helper.rb (removed)
# POST {api_url}/platform/user-accounts/v1/user/api-token/login
# POST {api_url}/platform/user-accounts/v1/user/api-token/jwt
request['Authorization'] = "Bearer #{access_token}"
```

After (2.0.0):

```ruby
# Sent on every request by the resource
'api-key' => access_key,
'api-secret' => secret_key,
```

Action: delete any custom code that calls the token endpoints or the helper module. You do not need to change your `access_key` and `secret_key` values.

### 2. TLS verification on by default

1.x set `VERIFY_NONE` for HTTPS. 2.0.0 verifies the server certificate.

Before (1.x): no setting; certificates were not checked.

After (2.0.0): verification is on. For a self-signed endpoint, opt out explicitly:

```ruby
chef360_nm_attribute_mapping 'inventory' do
  # ...
  ssl_verify false
end
```

Prefer adding your CA to the node's trust store. Use `ssl_verify false` only when you cannot.

### 3. `api_url`, `access_key` and `secret_key` are required

1.x read these from node attributes when the resource did not set them. 2.0.0 does not.

Before (1.x, not recommended):

```ruby
# attributes/default.rb
default['api_url'] = 'https://chef360.example.com'
default['access_key'] = '<access_key>'
default['secret_key'] = '<secret_key>'

mapping 'inventory' do
  nm_namespace 'inventory'
  chef_attrs chef_attrs_list
  action :map
end
```

After (2.0.0):

```ruby
creds = chef_vault_item('chef360', 'api_credentials')

chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  chef_attrs chef_attrs_list
  api_url 'https://chef360.example.com'
  access_key creds['access_key']
  secret_key creds['secret_key']
  action :map
end
```

Action: pass all three properties in every `chef360_nm_attribute_mapping` block. Move the values from attributes files into encrypted storage (see [chef360_nm_attribute_mapping.md](chef360_nm_attribute_mapping.md#sensitive-keys-from-an-encrypted-data-bag)). Remove the `default['api_url']`, `default['access_key']` and `default['secret_key']` lines.

### 4. Values are strings

1.x sent each value in its native type. 2.0.0 converts every value to a string, because the Chef 360 API defines `value` as a string.

| Source value | 1.x sent | 2.0.0 sends |
| --- | --- | --- |
| `'ubuntu'` | `"ubuntu"` | `"ubuntu"` |
| `8080` | `8080` | `"8080"` |
| `%w(alpha beta)` | `["alpha","beta"]` | `"[\"alpha\",\"beta\"]"` |

Action: if a consumer of the namespace expects numbers or arrays, parse the string on the consumer side. Namespaces written by 1.x hold typed values. The first 2.0.0 write replaces them with strings.

### 5. Ohai data comes from the node

1.x ran a fresh Ohai inside the resource with `Ohai::System.new.all_plugins`. 2.0.0 reads the attribute from the node, which already holds the Ohai data from the client run.

Before (1.x):

```ruby
ohai = ::Ohai::System.new
ohai.all_plugins
value = ohai.data.dig('memory', 'swap', 'total')
```

After (2.0.0):

```ruby
creds = chef_vault_item('chef360', 'api_credentials')

chef360_nm_attribute_mapping 'inventory' do
  chef_attrs [{ chef_attr_name: 'memory/swap/total', nm_attr_name: 'swap_total' }]
  # ...
end
```

The `memory/swap/total` path format is unchanged. Action: none for the chef_attr_name values. Missing values now raise `Ohai attribute '...' not found or is nil`.

### 6. Writes are idempotent

1.x sent a PATCH or PUT on every converge. 2.0.0 reads the namespace with a GET and writes only when a value or name differs. A converge with no change reports no updated resource.

Action: none. The semantics of PATCH and PUT are described in [chef360_nm_attribute_mapping.md](chef360_nm_attribute_mapping.md#idempotency-and-write-semantics).

### 7. Removed node attributes and run state

1.x wrote these, and nothing in the repository reads them:

- `node.default['courier']['node_id']`: removed. Read the node UUID from `node_guid_path` or the `node_id` property.
- `node.run_state['mapping_json']`: removed. Nothing is cached between runs.

Action: delete any recipe code that reads either value. If you need the node UUID, read the GUID file yourself, or use the `node_id` property.

### 8. Helper library removed

`libraries/api_token_helper.rb` (module `Ohaiserver::ApiTokenHelperHelpers`) is removed with the token exchange. Action: remove any `include Ohaiserver::ApiTokenHelperHelpers` in your own code.

### 9. Chef version and platforms

- `chef_version` is `>= 17.0`. Chef 16 can no longer use this cookbook.
- 1.x `metadata.rb` declared no `supports` lines. 2.0.0 declares AlmaLinux, Rocky, Red Hat `>= 8.0`, Ubuntu `>= 22.04`, SUSE `>= 15.0` and Windows `>= 10.0.20348`.
- macOS is not supported. No node-management-agent builds exist for it, so the GUID file path cannot be tested there.

Action: confirm your fleet is on a supported platform and Chef version before you upgrade.

### 10. Resource renamed

The `mapping` resource is now `chef360_nm_attribute_mapping`. There is no `mapping` alias. Action: rename every `mapping` block in your recipes and wrapper cookbooks; properties and actions keep their names.

Before (1.x):

```ruby
mapping 'inventory' do
  # ...
end
```

After (2.0.0):

```ruby
chef360_nm_attribute_mapping 'inventory' do
  # ...
end
```

## Additions

- `:remove` action, which deletes a whole namespace.
- `ssl_verify` property (default `true`).
- `node_id` property (optional UUID override).
- `node_guid_path` property (default is the node-management-agent path for each platform).
- `http_method` is unchanged in name and values (`:patch` or `:put`), but PUT now compares the full namespace before writing.

## Upgrade checklist

1. Set `chef_version` in your environment to Chef 17 or later.
   Rename every `mapping` resource block to `chef360_nm_attribute_mapping`.
2. Add `api_url`, `access_key` and `secret_key` to every `chef360_nm_attribute_mapping` block. Remove the `default[...]` lines that supplied them.
3. Decide on TLS. Install your CA, or add `ssl_verify false` for a self-signed endpoint.
4. Delete any token-exchange code and any reads of `node['courier']['node_id']` or `run_state['mapping_json']`.
5. If a consumer needs typed values, update it to parse strings.
6. Converge once. The first run writes the string values. A second converge should report no updated resources.
7. For a namespace you are retiring, use `action :remove`.
