# chef360_nm_attribute_mapping

Custom resource that reads Chef Infra node attributes and Ohai data and writes them to a namespace on the Chef 360 Node Management API.

## Actions

| Action | Description |
| --- | --- |
| `:map` (default) | Reads the node GUID, GETs the node from Chef 360, and PATCHes or PUTs the namespace only if the server differs. |
| `:remove` | Deletes the whole namespace (`nm_namespace`) from the node. Does nothing if the namespace is already empty. |

Both actions validate `nm_namespace` before any API call. `:map` also raises if `chef_attrs` is empty.

## Properties

| Property | Type | Default | Required | Description |
| --- | --- | --- | --- | --- |
| `nm_namespace` | String | resource name | yes (name property) | Chef 360 namespace that receives the attributes. Protected names are rejected (see below). |
| `chef_attrs` | Array of Hash | `[]` | for `:map` | Attributes to send. Each entry has `chef_attr_name` (required) and `nm_attr_name` (optional). See [Attribute names](#attribute-names). |
| `api_url` | String | none | yes | Base URL of the Chef 360 API host, without `/node/management/v1`. A trailing `/` is removed. |
| `access_key` | String | none | yes | Value for the `api-key` header. Sensitive: not shown in output. |
| `secret_key` | String | none | yes | Value for the `api-secret` header. Sensitive: not shown in output. |
| `http_method` | Symbol | `:patch` | no | `:patch` or `:put`. Chooses how `:map` writes. See [Idempotency](#idempotency-and-write-semantics). |
| `ssl_verify` | true / false | `true` | no | `true` verifies the server certificate. `false` disables verification. See [TLS](#tls). |
| `node_id` | String | read from `node_guid_path` | no | Node UUID. Must match `8-4-4-4-12` hex format. When unset, the resource reads it from the GUID file. |
| `node_guid_path` | String | see below | no | File that holds the node UUID written by the node-management-agent. |

Default for `node_guid_path`:

- Linux: `/hab/svc/node-management-agent/data/node_guid`
- Windows: `C:/hab/svc/node-management-agent/data/node_guid`

### Protected namespaces

`nm_namespace` is compared case-insensitively. These names are rejected because the node-management-agent owns them: `agent`, `aws`, `enroll`, `gohai`, `azure`.

### Attribute names

`chef_attr_name` takes one of two formats:

| Format | Example | Read from |
| --- | --- | --- |
| Node attribute | `node['chef360_test']['environment']` | The node attribute at that path. Each `['key']` segment is one level. |
| Ohai path | `memory/swap/total` | The node's automatic (Ohai) data. Segments are separated by `/`. |

Both formats use `node.read`. A missing value or a `nil` value raises an error that names the attribute.

`nm_attr_name` is the name stored in Chef 360. Two rules apply:

- If you set `nm_attr_name`, the resource lowercases it before sending.
- If you omit it, the name is the last segment of the path, with its original case. For example, `memory/swap/total` is sent as `total`.

Use `nm_attr_name` whenever you want a predictable name. Names must be unique within one resource (compared after lowercasing explicit names): the Chef 360 API answers HTTP 500 for duplicates, so the resource raises a clear error before sending anything. For example, `memory/total` and `cpu/total` both default to `total`, so give them distinct `nm_attr_name` values.

### Value rules

Every value is sent as a string, because the Chef 360 API schema defines `value` as a string:

- A String value is sent unchanged.
- Any other value (Integer, Float, Boolean, Array, Hash) is sent as its JSON text. For example, `8080` becomes `"8080"` and `["alpha","beta"]` becomes `"[\"alpha\",\"beta\"]"`.

Comparison uses these same strings, so a value type change alone counts as a difference.

## Idempotency and write semantics

On every `:map` run the resource:

1. Validates `nm_namespace` and `chef_attrs`.
2. Reads the node UUID (from `node_id` or `node_guid_path`).
3. Builds the desired list of `{name, value}` pairs from the node.
4. Sends `GET /node/management/v1/nodes/<node_id>` and keeps the attributes whose `namespace` equals `nm_namespace`.
5. Compares. If the namespace already matches, it logs at debug level and makes no write. Otherwise it sends one write inside `converge_by`.

The write method depends on `http_method`:

- **PATCH** (default). Replaces the value of each named attribute and adds any attribute that is missing. Attributes already in the namespace that are not in `chef_attrs` are left alone. The check passes when every desired `name` has the desired `value`.
- **PUT**. Replaces the whole namespace with the desired list. The check passes only when the server's namespace matches the desired list exactly, with no extra names.

`:remove` GETs the node, and if the namespace has attributes it sends `DELETE /node/management/v1/nodes/<node_id>/attributes/<nm_namespace>`. The DELETE removes the whole namespace.

Why-run: the GET still runs, so the output shows the real state. Writes are skipped and reported as "would" changes.

## HTTP and authentication

Requests go to `<api_url>/node/management/v1`. Every request sends:

- `api-key: <access_key>`
- `api-secret: <secret_key>`
- `Accept: application/json`
- `Content-Type: application/json`

Failed requests raise `Chef 360 API <METHOD> <path> failed: HTTP <code> <body>`. The access and secret keys are never written to the log.

### Getting an API access key and secret key

Create a token pair with `chef-platform-auth-cli` ([Chef 360 docs: Create and use tokens](https://docs.chef.io/360/1.7/use/developers/account_settings/use_api_tokens/)):

1. In the Chef 360 Platform API/UI settings, enable **Enable authentication by API token**.
2. Create a dedicated token (do not reuse your personal registration keys):

   ```shell
   chef-platform-auth-cli user-account self create-token \
     --body '{"expiration": "<EXPIRATION_DATE>", "name": "<TOKEN_NAME>"}' \
     --profile <PROFILE_NAME>
   ```

   `<EXPIRATION_DATE>` is ISO 8601 (for example `2029-12-31T11:42:23-05:00`) and `<TOKEN_NAME>` must be unique in the organizational unit. The token has the access rights of the profile you use, so use a profile with the least privilege that can modify node attributes.
3. The response contains `accessKey` and `secretKey`. The secret is shown once: store both immediately in encrypted storage (see below). They map to the resource's `access_key` and `secret_key` properties.

Tokens expire; rotate them before the expiration date. The cookbook's tests ran with a tenant-admin token; the minimum role for updating node attributes is not verified here.

Never put the keys in attribute files, policy files or source control.

## TLS

`ssl_verify` defaults to `true`, which verifies the server certificate against the system trust store.

Set `ssl_verify false` only when the endpoint uses a self-signed or private certificate that you cannot add to the trust store. It turns off certificate verification for that resource. Prefer installing your CA.

## Examples

The examples read the keys from a Chef Vault item (`chef_vault_item` is built into Chef Infra Client 17+; use an encrypted data bag or a secrets manager the same way). Create the item with `knife vault create chef360 api_credentials '{"access_key":"...","secret_key":"..."}' ...`. Each example assumes:

```ruby
creds = chef_vault_item('chef360', 'api_credentials')
```

### Map Ohai and node attributes with PATCH

```ruby
chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  chef_attrs [
    { chef_attr_name: 'platform', nm_attr_name: 'platform_name' },
    { chef_attr_name: 'hostname', nm_attr_name: 'host_name' },
    { chef_attr_name: "node['policy_group']", nm_attr_name: 'policy_group' },
    { chef_attr_name: 'memory/swap/total', nm_attr_name: 'swap_total' },
  ]
  api_url 'https://chef360.example.com'
  access_key creds['access_key']
  secret_key creds['secret_key']
  action :map
end
```

### Replace the whole namespace with PUT

```ruby
chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  chef_attrs [
    { chef_attr_name: "node['chef360']['environment']", nm_attr_name: 'environment' },
    { chef_attr_name: "node['chef360']['service_port']", nm_attr_name: 'service_port' },
  ]
  api_url 'https://chef360.example.com'
  access_key creds['access_key']
  secret_key creds['secret_key']
  http_method :put
  action :map
end
```

### Remove a namespace

```ruby
chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  api_url 'https://chef360.example.com'
  access_key creds['access_key']
  secret_key creds['secret_key']
  action :remove
end
```

### Self-signed endpoint (TLS verification off)

```ruby
chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  chef_attrs [{ chef_attr_name: 'platform', nm_attr_name: 'platform_name' }]
  api_url 'https://chef360.internal.example.com:8443'
  access_key creds['access_key']
  secret_key creds['secret_key']
  ssl_verify false
  action :map
end
```

### Sensitive keys from an encrypted data bag

Store the keys in an encrypted data bag item (placeholder names below). Keep the item's encryption key out of source control.

```ruby
chef360_creds = Chef::EncryptedDataBagItem.load('chef360', 'production')

chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  chef_attrs [{ chef_attr_name: 'platform', nm_attr_name: 'platform_name' }]
  api_url chef360_creds['api_url']
  access_key chef360_creds['access_key']
  secret_key chef360_creds['secret_key']
  action :map
end
```

Chef Vault or a secrets manager works the same way: read the values in the recipe and pass them to the properties.

### Explicit node UUID

```ruby
chef360_nm_attribute_mapping 'inventory' do
  nm_namespace 'inventory'
  node_id '00000000-0000-4000-8000-000000000000'
  chef_attrs [{ chef_attr_name: 'platform', nm_attr_name: 'platform_name' }]
  api_url 'https://chef360.example.com'
  access_key creds['access_key']
  secret_key creds['secret_key']
  action :map
end
```

## Errors

| Situation | Message starts with |
| --- | --- |
| Protected or invalid `nm_namespace` | `is a protected namespace` (or the callback message) |
| `chef_attrs` entry malformed | `each entry must be a Hash with a String chef_attr_name` |
| `chef_attrs` empty on `:map` | `chef_attrs must contain at least one entry` |
| GUID file missing, empty or not a UUID | `Node GUID file not found`, `Node ID is empty`, `Invalid Node ID format` |
| Attribute missing or nil | `Node attribute '...' not found or is nil` or `Ohai attribute '...' not found or is nil` |
| API error | `Chef 360 API <METHOD> <path> failed: HTTP <code>` |
