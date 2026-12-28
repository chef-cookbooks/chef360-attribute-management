# frozen_string_literal: true

# Reads the request log and state written by the mock Chef 360 API
# (test/cookbooks/chef360_test/files/default/mock_server.rb) on the node.
mock_dir = ENV['CHEF360_MOCK_DIR'] || (os.windows? ? 'C:/chef360-mock' : '/var/lib/chef360-mock')

mock_json = lambda do |name, default|
  content = file("#{mock_dir}/#{name}").content.to_s
  content.empty? ? default : JSON.parse(content)
end

# Throwaway credentials generated per node by the chef360_test::mock_server recipe.
credentials = mock_json.call('credentials.json', {})

requests = mock_json.call('requests.json', [])
state = mock_json.call('state.json', {})
deletes = requests.select { |r| r['method'] == 'DELETE' }

control 'chef360-remove-01' do
  impact 1.0
  title 'Mapping :remove sends exactly one DELETE with credentials'
  desc 'Two converges ran; the second must not delete because the namespace is already gone.'

  describe 'DELETE requests' do
    subject { deletes }
    its('length') { should eq 1 }
  end

  describe 'rejected requests' do
    subject { requests.select { |r| r['status'] == 401 } }
    its('length') { should eq 0 }
  end

  deletes.each do |req|
    describe 'DELETE request' do
      it 'targets the namespace endpoint' do
        expect(req['path']).to match(%r{/node/management/v1/nodes/c0ffee00-0000-4000-8000-000000000360/attributes/chef360_remove\z})
      end

      it 'carries api-key and api-secret headers' do
        expect(req['headers']['api-key']).to eq credentials['access_key']
        expect(req['headers']['api-secret']).to eq credentials['secret_key']
      end
    end
  end
end

control 'chef360-remove-02' do
  impact 1.0
  title 'Namespace no longer exists server-side and nothing was written'

  describe 'server state' do
    subject { state }
    it { should_not have_key 'chef360_remove' }
  end

  describe 'write requests' do
    subject { requests.select { |r| %w(PATCH PUT).include?(r['method']) } }
    its('length') { should eq 0 }
  end
end
