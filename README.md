# chef360-attribute-management

Pushes Chef Infra node attributes and Ohai data into a namespace on the [Chef 360](https://docs.chef.io/) Node Management API. One custom resource, `chef360_nm_attribute_mapping`, does the work: it reads the values you list, compares them with what Chef 360 already holds for that namespace, and writes only when something differs.

Version 2.0.0 is a breaking release. Read [documentation/migration.md](documentation/migration.md) before upgrading from 1.x.

## Requirements

- Chef Infra Client `>= 17.0` (`chef_version '>= 17.0'` in `metadata.rb`).
- A Chef 360 Node Management API endpoint, plus an api-key / api-secret pair for it.
- The node-management-agent on the node, which writes the node GUID file that `chef360_nm_attribute_mapping` reads (default location below).
- Supported platforms, from `metadata.rb`:
  - AlmaLinux `>= 8.0`, Rocky Linux `>= 8.0`, Red Hat Enterprise Linux `>= 8.0`
  - Ubuntu `>= 22.04`
  - SUSE Linux Enterprise `>= 15.0`
  - Windows `>= 10.0.20348`
- macOS is not supported. No node-management-agent builds exist for it.

## Installation

Add the cookbook to your `Policyfile.rb`:

```ruby
cookbook 'chef360-attribute-management', '~> 2.0'
```

Lock and push the policy with your usual Policyfile workflow.

## Quickstart

Put the Chef 360 credentials in encrypted storage (Chef Vault, an encrypted data bag, or a secrets manager). Do not put them in attributes files in source control. Create the access key and secret key as described in [Getting an API access key and secret key](documentation/chef360_nm_attribute_mapping.md#getting-an-api-access-key-and-secret-key). Then use the resource in a recipe or a wrapper cookbook:

```ruby
creds = chef_vault_item('chef360', 'api_credentials')

attrs_to_map = [
  { chef_attr_name: 'platform', nm_attr_name: 'platform_name' },
  { chef_attr_name: 'hostname', nm_attr_name: 'host_name' },
  { chef_attr_name: "node['policy_group']", nm_attr_name: 'policy_group' },
]

chef360_nm_attribute_mapping 'example-namespace' do
  nm_namespace 'example-namespace'
  chef_attrs attrs_to_map
  api_url 'https://chef360.example.com'
  access_key creds['access_key']
  secret_key creds['secret_key']
  action :map
end
```

`nm_namespace` defaults to the resource name, so the `nm_namespace` line above is optional. Every property, action and default is listed in [documentation/chef360_nm_attribute_mapping.md](documentation/chef360_nm_attribute_mapping.md).

## Documentation

| Document | Contents |
| --- | --- |
| [documentation/chef360_nm_attribute_mapping.md](documentation/chef360_nm_attribute_mapping.md) | Resource reference: actions, properties, attribute name formats, value rules, idempotency, TLS, authentication, examples |
| [documentation/migration.md](documentation/migration.md) | Upgrading from 1.x to 2.0.0: breaking changes with before and after examples |
| [AGENTS.md](AGENTS.md) | Repository guide for coding agents and maintainers: layout, commands, rules |
| [CHANGELOG.md](CHANGELOG.md) | Release history |

## Testing

Linting uses Cookstyle. CI runs `cookstyle --display-cop-names`:

```shell
cookstyle
```

Unit tests are ChefSpec (RSpec). Run them through the Chef-embedded Ruby so local and CI use the same Ruby environment:

```shell
chef exec rspec
```

Integration tests use Test Kitchen with InSpec. Three Kitchen files exist. Select one with `KITCHEN_YAML`:

| File | Driver | Platforms |
| --- | --- | --- |
| `kitchen.yml` (default) | Vagrant | AlmaLinux 8/9/10, Rocky 10, Ubuntu 22.04/24.04/26.04, Windows 2022/2025 |
| `kitchen.dokken.yml` | Dokken (Docker) | AlmaLinux 8/9/10, Rocky 10, Ubuntu 22.04/24.04/26.04, SLES 15/16 |
| `kitchen.exec.yml` | exec, on Windows hosts | Windows 2022/2025 |

Each file has three suites: `default` (`:map`), `put` (`http_method :put`) and `remove` (`:remove`). Instance names drop the dots from platform names, so Ubuntu 24.04 is `ubuntu-2404`:

```shell
KITCHEN_YAML=kitchen.dokken.yml kitchen test default-ubuntu-2404 --destroy=always
```

The tests use a mock Chef 360 API (`test/cookbooks/chef360_test/files/default/mock_server.rb`) and fake credentials. No real key is needed.

## Contributing

Read [AGENTS.md](AGENTS.md) before changing code. It covers the commit format, the Cookstyle-only lint rule, and the rule that secrets never enter the repository.

To report a security issue, follow [SECURITY.md](SECURITY.md). Participation is governed by the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

See [LICENSE](LICENSE).
