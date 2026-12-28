# AGENTS.md

Guide for coding agents and maintainers working in this repository. It covers the layout, the commands to run, and the rules that are not obvious from the code.

## Purpose

`chef360-attribute-management` is a Chef Infra cookbook. It provides one custom resource, `chef360_nm_attribute_mapping`, which pushes node and Ohai attributes into a Chef 360 Node Management namespace. Version 2.0.0 is the current major release.

## Layout

| Path | Contents |
| --- | --- |
| `resources/chef360_nm_attribute_mapping.rb` | The only resource: properties, `action_class` helpers, `:map` and `:remove` actions. |
| `metadata.rb` | Cookbook name, version, `chef_version '>= 17.0'`, supported platforms. |
| `Policyfile.rb` | Policy for Test Kitchen. Defines the named run lists `map`, `put` and `remove`. |
| `Policyfile.lock.json` | Generated lock file. Do not hand-edit. |
| `kitchen.yml` | Vagrant Test Kitchen config. Local use only. |
| `kitchen.dokken.yml` | Dokken (Docker) Kitchen config. Used by CI. |
| `kitchen.exec.yml` | exec-driver Kitchen config for Windows runners. Used by CI. |
| `test/cookbooks/chef360_test/` | Test fixture cookbook: `recipes/map.rb`, `put.rb`, `remove.rb`, `mock_server.rb` (in `files/default/`) and the mock API setup in `recipes/mock_server.rb`. |
| `test/cookbooks/chef360_example/` | Example wrapper cookbook that shows the resource in a recipe. |
| `test/integration/{default,put,remove}/` | InSpec controls, one profile per Kitchen suite. |
| `spec/` | ChefSpec unit tests. Put new specs here. |
| `documentation/` | `chef360_nm_attribute_mapping.md` (resource reference) and `migration.md` (1.x to 2.0.0). |
| `.github/workflows/` | `ci.yml` (entry point), `lint.yml`, `unit.yml`, `integration.yml`. |
| `chefignore` | Files excluded when the cookbook is uploaded to a Chef server. |

## Architecture rules

- **Resource-driven only.** There are no `recipes/` and no `attributes/` in the main cookbook. Do not add them. Test fixtures under `test/cookbooks/` are the only place for recipes and attributes.
- **Defaults live on the resource.** Use property defaults, `lazy` blocks, or helpers in `action_class`. Do not reintroduce `node['chef360-attribute-management']` as an API.
- **Do not write node attributes or run state.** The 1.x writes to `node.default['courier']['node_id']` and `node.run_state['mapping_json']` were removed in 2.0.0. Do not bring them back.
- **Use `Chef::HTTP::Simple`, not `http_request`.** The resource needs per-resource TLS control (`ssl_verify`) and the GET response body for idempotency. `http_request` provides neither.
- **Keep `unified_mode true`** on the resource so that `converge_by` and nested resources converge in order.
- **Keep the GET before the write.** `:map` compares the namespace first and writes only when it differs. Removing the comparison makes every run report an update.
- **Stringify every value.** The Chef 360 API defines `value` as a string. Keep the rule in `stringify`.

## Commands

Run these from the repository root.

```shell
cookstyle                                    # lint (CI runs: cookstyle --display-cop-names)
chef exec rspec                              # unit tests (ChefSpec; same Ruby env as CI)
KITCHEN_YAML=kitchen.dokken.yml kitchen test default-ubuntu-2404 --destroy=always
KITCHEN_YAML=kitchen.exec.yml kitchen test default-windows-2022 --destroy=always
kitchen test default-almalinux-9             # kitchen.yml (Vagrant), local only
```

Rules for commands:

- **Lint with `cookstyle` only.** Do not run `rubocop-chef`, and do not add a `require:` line to `.rubocop.yml`. `.rubocop.yml` is intentionally minimal (`AllCops: NewCops: enable`).
- **Kitchen instance names** drop dots from platform names: `ubuntu-24.04` becomes `ubuntu-2404`. Suite names are `default`, `put` and `remove`.
- **Select the Kitchen file with `KITCHEN_YAML`.** Test Kitchen loads `kitchen.yml` when the variable is unset.

## Policyfile and suites

- `Policyfile.rb` defines the run lists. Each suite selects one with `named_run_list` at the suite level in the Kitchen file. Do not put run lists inside platforms.
- Run lists: `map` -> `recipe[chef360_test::map]`, `put` -> `recipe[chef360_test::put]`, `remove` -> `recipe[chef360_test::remove]`.
- Each Kitchen file has the same three suites with the same InSpec profile paths. Keep them identical when you edit one.

## Platform lists must match

Platforms are defined in three places and must stay consistent:

- `kitchen.yml` (Vagrant): AlmaLinux 8/9/10, Rocky 10, Ubuntu 22.04/24.04/26.04, Windows 2022/2025.
- `kitchen.dokken.yml` (Dokken): the same Linux platforms plus SLES 15/16.
- `kitchen.exec.yml` (exec): Windows 2022/2025, one per GitHub runner label.
- `.github/workflows/integration.yml` matrix: must list the same platforms as the Kitchen file it selects. Its Dokken matrix uses the instance names (`ubuntu-2404`), not the platform names.
- `metadata.rb` `supports` must cover the same families.

Known gaps are recorded in `kitchen.yml`'s header: no SLES Vagrant box exists, and Dokken publishes no Rocky 8 or 9 images. macOS is out of scope. Do not add a platform to one file only.

## Security

- **Never commit secrets.** Access keys, secret keys, API URLs for real environments, and node UUIDs from real nodes stay out of the repository. Use placeholders such as `<access_key>` and `chef360.example.com`.
- **Test credentials are fake.** The mock API accepts `test-access-key` and `test-secret-key` only. Do not replace them with real credentials in fixtures.
- **Never log keys.** `access_key` and `secret_key` are declared `sensitive: true`. Do not print them, do not put them in `log` messages, and do not echo request headers. Error messages include the HTTP status and body only.
- **Redact in docs.** Documentation uses placeholders. Do not paste a live URL, key or GUID.

## Commits, pull requests and releases

- **Conventional Commits.** Use `feat:`, `fix:`, `docs:`, `test:`, `ci:` and so on. A breaking change uses `feat!:` or a `BREAKING CHANGE:` footer.
- **Signed-off commits.** Every commit has a `Signed-off-by:` line (`git commit -s`).
- **AI footnote.** When public text (PR descriptions, release notes, issue comments) says work was AI-assisted, the only footnote is `*Assisted by AI*`. Do not name the tool or model.
- **Changelog.** `CHANGELOG.md` gets an entry for each released version. Add the entry in the same change as the version bump in `metadata.rb`.
- **Maintainer merges and releases.** Corey merges pull requests and cuts releases. Agents do not merge, tag, publish or push to a remote unless Corey asks.
- **Agents do not stage or commit** unless the task says so.

## Verify before handing off

1. `cookstyle` passes.
2. `chef exec rspec` passes.
3. The Kitchen suites you touched pass against `kitchen.dokken.yml` at minimum.
4. `documentation/chef360_nm_attribute_mapping.md` matches `resources/chef360_nm_attribute_mapping.rb`. Re-read the properties, actions and defaults after any resource change.
