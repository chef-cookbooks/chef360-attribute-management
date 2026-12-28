# chef360-attribute-management CHANGELOG

This file is used to list changes made in each version of the chef360-attribute-management cookbook.

## 2.0.0 (2026-12-28)

Breaking release. See [documentation/migration.md](documentation/migration.md) for before and after examples.

### Breaking changes

- The `mapping` resource is renamed `chef360_nm_attribute_mapping`. There is no `mapping` alias.
- Authentication: the OAuth-style token exchange (`api-token/login` and `api-token/jwt`) is removed. Every request sends the `api-key` and `api-secret` headers.
- TLS: `ssl_verify` defaults to `true`. 1.x used `VERIFY_NONE`.
- `api_url`, `access_key` and `secret_key` are required. They no longer default to `node['api_url']`, `node['access_key']` and `node['secret_key']`.
- Values are sent as strings. Non-string values are sent as JSON text.
- Ohai attributes are read from the node instead of re-running Ohai inside the resource.
- Writes are idempotent: the resource GETs the namespace and writes only when it differs. 1.x wrote on every run.
- Removed `node.default['courier']['node_id']` and `node.run_state['mapping_json']`.
- Removed `libraries/api_token_helper.rb` (`Ohaiserver::ApiTokenHelperHelpers`).
- `chef_version` is `>= 17.0` (was `>= 16.0`).
- Declared supported platforms in `metadata.rb`: AlmaLinux, Rocky, Red Hat `>= 8.0`, Ubuntu `>= 22.04`, SUSE `>= 15.0`, Windows `>= 10.0.20348`. macOS is not supported.

### Additions

- `:remove` action deletes a whole namespace.
- `ssl_verify` property (default `true`).
- `node_id` property (optional UUID override).
- `node_guid_path` property (default is the node-management-agent path for each platform).
- `# frozen_string_literal: true` on the resource and test cookbooks.
- Documentation: `documentation/chef360_nm_attribute_mapping.md` (resource reference) and `documentation/migration.md`. README and `AGENTS.md` rewritten.
- Test suite: ChefSpec, Test Kitchen (Vagrant, Dokken, exec on Windows), InSpec profiles for `default`, `put` and `remove`, and a mock Chef 360 API.
- CI: GitHub Actions workflows for Cookstyle, RSpec, and Kitchen on Dokken and Windows runners.

### Removals

- `test/example/` (replaced by `test/cookbooks/chef360_example/`).
- The 1.x `test/integration/default/default_test.rb` (replaced by InSpec controls).

## 1.0.0

First release.

## 1.0.2
Fixed the issue for http error 307

## 1.0.3
Fixed the ssl connect issue from node