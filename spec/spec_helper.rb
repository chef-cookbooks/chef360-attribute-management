# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'
require 'rspec/expectations'

# Compatibility shim: chefspec 9.3.6 requires
# 'rspec/matchers/expecteds_for_multiple_diffs', which rspec-expectations
# >= 3.13.6 renamed to MultiMatcherDiff. Alias it when the old file is gone.
begin
  require 'rspec/matchers/expecteds_for_multiple_diffs'
rescue LoadError
  require 'rspec/matchers/multi_matcher_diff'
  RSpec::Matchers.const_set(:ExpectedsForMultipleDiffs, RSpec::Matchers::MultiMatcherDiff)
  $LOADED_FEATURES << 'rspec/matchers/expecteds_for_multiple_diffs.rb'
  $LOADED_FEATURES << File.join(Gem.loaded_specs['rspec-expectations'].full_gem_path, 'lib/rspec/matchers/expecteds_for_multiple_diffs.rb')
end

require 'chefspec'

# This repository root *is* the cookbook. ChefSpec needs a cookbook_path whose
# child directory matches the cookbook name, so symlink the repo into a tmpdir.
# (Resolving Policyfile.rb would need network access and pulls in the kitchen
# fixture cookbooks; the unit specs use inline recipes instead.)
SPEC_REPO_ROOT = File.expand_path('..', __dir__)
SPEC_COOKBOOK_PATH = Dir.mktmpdir('chef360-cookbooks')
FileUtils.ln_s(SPEC_REPO_ROOT, File.join(SPEC_COOKBOOK_PATH, 'chef360-attribute-management'))
at_exit { FileUtils.rm_rf(SPEC_COOKBOOK_PATH) }

RSpec.configure do |config|
  config.color = true
  config.formatter = :documentation
  config.log_level = :error
  config.cookbook_path = SPEC_COOKBOOK_PATH
  config.expect_with(:rspec) { |c| c.syntax = :expect }
end
