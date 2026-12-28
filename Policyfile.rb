# frozen_string_literal: true

# Policyfile.rb - used by Test Kitchen only (see kitchen*.yml).
# Suites select a named run list at the suite level in the kitchen files.
#
# For more information on the Policyfile feature, visit
# https://docs.chef.io/policyfile/

name 'chef360-attribute-management'

default_source :supermarket

# Used when no named run list is selected.
run_list 'chef360_test::map'

cookbook 'chef360-attribute-management', path: '.'
cookbook 'chef360_test', path: 'test/cookbooks/chef360_test'

named_run_list :map, 'recipe[chef360_test::map]'
named_run_list :put, 'recipe[chef360_test::put]'
named_run_list :remove, 'recipe[chef360_test::remove]'
