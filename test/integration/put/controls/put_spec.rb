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
writes = requests.select { |r| r['method'] == 'PUT' }
expected_names = %w(platform_family environment service_port tags)

control 'chef360-put-01' do
  impact 1.0
  title 'Mapping sends exactly one PUT with credentials and string values'
  desc 'Two converges ran; the second must not write because the mock API already holds the values.'

  describe 'requests received by the mock API' do
    subject { requests }
    it { should_not be_empty }
  end

  describe 'write requests (PUT)' do
    subject { writes }
    its('length') { should eq 1 }
  end

  describe 'rejected requests' do
    subject { requests.select { |r| r['status'] == 401 } }
    its('length') { should eq 0 }
  end

  writes.each do |req|
    describe 'PUT request' do
      it 'targets the namespace endpoint' do
        expect(req['path']).to match(%r{/node/management/v1/nodes/c0ffee00-0000-4000-8000-000000000360/attributes/chef360_put\z})
      end

      it 'carries api-key and api-secret headers' do
        expect(req['headers']['api-key']).to eq credentials['access_key']
        expect(req['headers']['api-secret']).to eq credentials['secret_key']
      end

      it 'sends every attribute with a string value' do
        attrs = JSON.parse(req['body'])
        attrs = attrs['attributes'] if attrs.is_a?(Hash)
        expect(attrs.map { |a| a['name'] }).to match_array expected_names
        expect(attrs.map { |a| a['value'] }).to all(be_a(String))
      end
    end
  end
end

control 'chef360-put-02' do
  impact 1.0
  title 'Server-side namespace holds the stringified values'

  describe 'namespace chef360_put' do
    subject { state['chef360_put'] }
    its(['environment']) { should eq 'ci' }
    its(['service_port']) { should eq '8080' }
    its(['tags']) { should eq '["alpha","beta"]' }
    its(['platform_family']) { should_not be_empty }
  end
end

control 'chef360-put-03' do
  impact 1.0
  title 'Second converge was idempotent: node was read again but not rewritten'

  describe 'GET node requests' do
    subject { requests.select { |r| r['method'] == 'GET' } }
    its('length') { should be >= 1 }
  end

  describe 'DELETE requests' do
    subject { requests.select { |r| r['method'] == 'DELETE' } }
    its('length') { should eq 0 }
  end
end

control 'chef360-put-04' do
  impact 1.0
  title 'PUT replaces the namespace (seeded stale attribute is gone)'

  describe 'namespace chef360_put' do
    subject { state['chef360_put'] }
    its(['obsolete']) { should be_nil }
    its('keys') { should match_array expected_names }
  end
end
