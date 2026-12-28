# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'tmpdir'

# Stand-in for Net::HTTPClientException carrying a #response.
class FakeApiError < StandardError
  attr_reader :response

  def initialize(code, body)
    super('boom')
    @response = Struct.new(:code, :body).new(code, body)
  end
end

NODE_ID = '123e4567-e89b-12d3-a456-426614174000'
API_URL = 'https://chef360.example.com/'
ACCESS = 'AKIA-super-access'
SECRET = 'sup3r-secret-value'
BASE = 'https://chef360.example.com/node/management/v1'

describe 'chef360_nm_attribute_mapping' do
  step_into :chef360_nm_attribute_mapping
  platform 'ubuntu', '24.04'

  automatic_attributes['kernel'] = { 'release' => '6.8.0', 'cpu_count' => 4 }
  automatic_attributes['cpu'] = { 'total' => 8, 'real' => 2 }
  default_attributes['myapp'] = { 'enabled' => true, 'conf' => { 'a' => 1 }, 'name' => 'web' }

  let(:http) { instance_double(Chef::HTTP::Simple) }
  let(:requests) { [] }
  let(:existing) { [] } # attributes the API reports for the node
  let(:get_body) { { 'kind' => 'object', 'code' => 200, 'item' => { 'attributes' => existing } }.to_json }

  before do
    allow(Chef::HTTP::Simple).to receive(:new).and_return(http)
    allow(http).to receive(:request) do |method, path, headers, body|
      requests << { method: method, path: path, headers: headers, body: body }
      method == :GET ? get_body : '{}'
    end
  end

  def writes
    requests.reject { |r| r[:method] == :GET }
  end

  def api_attr(name, value, ns = 'custom')
    { 'name' => name, 'namespace' => ns, 'value' => value }
  end

  def converge_with(&block)
    ChefSpec::SoloRunner.new(platform: 'ubuntu', version: '24.04', step_into: ['chef360_nm_attribute_mapping']) do |node|
      node.automatic['kernel'] = { 'release' => '6.8.0', 'cpu_count' => 4 }
      node.automatic['cpu'] = { 'total' => 8, 'real' => 2 }
      node.default['myapp'] = { 'enabled' => true, 'conf' => { 'a' => 1 }, 'name' => 'web' }
    end.converge_block(&block)
  end

  context 'with a node_id property and the default PATCH method' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        chef_attrs [
          { chef_attr_name: 'kernel/release', nm_attr_name: 'KERNEL_Release' },
          { 'chef_attr_name' => "node['myapp']['name']" },
        ]
      end
    end

    it 'GETs the node then PATCHes the namespace with downcased names' do
      chef_run
      expect(requests.map { |r| r[:method] }).to eq(%i(GET PATCH))
      expect(requests.first[:path]).to eq("nodes/#{NODE_ID}")
      expect(writes.first[:path]).to eq("nodes/#{NODE_ID}/attributes/custom")
      expect(JSON.parse(writes.first[:body])).to eq([
                                                      { 'name' => 'kernel_release', 'value' => '6.8.0' },
                                                      { 'name' => 'name', 'value' => 'web' },
                                                    ])
    end

    it 'sends api-key and api-secret headers' do
      chef_run
      requests.each do |r|
        expect(r[:headers]).to include('api-key' => ACCESS, 'api-secret' => SECRET)
      end
    end

    it 'builds the client against the base URL with verify_peer' do
      chef_run
      expect(Chef::HTTP::Simple).to have_received(:new).with(BASE, ssl_verify_mode: :verify_peer).at_least(:once)
    end

    it 'does not leak secrets into resource descriptions' do
      chef_run
      expect(chef_run.find_resource(:chef360_nm_attribute_mapping, 'custom').to_text).not_to include(SECRET)
    end
  end

  context 'with ssl_verify false' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        ssl_verify false
        chef_attrs [{ chef_attr_name: 'kernel/release' }]
      end
    end

    it 'passes :verify_none' do
      chef_run
      expect(Chef::HTTP::Simple).to have_received(:new).with(BASE, ssl_verify_mode: :verify_none).at_least(:once)
    end
  end

  context 'with http_method :put' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        http_method :put
        chef_attrs [{ chef_attr_name: 'kernel/release' }]
      end
    end

    it 'PUTs the namespace' do
      chef_run
      expect(writes.map { |r| r[:method] }).to eq([:PUT])
      expect(writes.first[:path]).to eq("nodes/#{NODE_ID}/attributes/custom")
    end

    context 'when the API holds exactly the desired set' do
      let(:existing) { [api_attr('release', '6.8.0')] }

      it 'does not write' do
        chef_run
        expect(writes).to be_empty
      end
    end

    context 'when the API holds an extra attribute (PUT replaces)' do
      let(:existing) { [api_attr('release', '6.8.0'), api_attr('stale', 'x')] }

      it 'writes' do
        chef_run
        expect(writes.map { |r| r[:method] }).to eq([:PUT])
      end
    end
  end

  context 'PATCH idempotency' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        chef_attrs [{ chef_attr_name: 'kernel/release' }]
      end
    end

    context 'when current is a superset of desired' do
      let(:existing) { [api_attr('release', '6.8.0'), api_attr('other', 'x')] }

      it 'does not write' do
        chef_run
        expect(writes).to be_empty
      end
    end

    context 'when the value differs' do
      let(:existing) { [api_attr('release', '5.0')] }

      it 'writes' do
        chef_run
        expect(writes.map { |r| r[:method] }).to eq([:PATCH])
      end
    end

    context 'when only another namespace holds the attribute' do
      let(:existing) { [api_attr('release', '6.8.0', 'other-ns')] }

      it 'writes' do
        chef_run
        expect(writes.map { |r| r[:method] }).to eq([:PATCH])
      end
    end

    context 'when the API returns no attributes key at all' do
      let(:get_body) { { 'item' => {} }.to_json }

      it 'writes' do
        chef_run
        expect(writes.map { |r| r[:method] }).to eq([:PATCH])
      end
    end
  end

  context 'value stringification' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        chef_attrs [
          { chef_attr_name: 'cpu/total' },
          { chef_attr_name: "node['myapp']['enabled']" },
          { chef_attr_name: "node['myapp']['conf']" },
        ]
      end
    end

    it 'sends Integer, true and Hash values as strings' do
      chef_run
      body = JSON.parse(writes.first[:body])
      expect(body).to eq([
                           { 'name' => 'total', 'value' => '8' },
                           { 'name' => 'enabled', 'value' => 'true' },
                           { 'name' => 'conf', 'value' => '{"a":1}' },
                         ])
      expect(body.map { |b| b['value'] }).to all(be_a(String))
    end
  end

  context 'with :remove' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        action :remove
      end
    end

    context 'when the namespace has attributes' do
      let(:existing) { [api_attr('release', '6.8.0')] }

      it 'DELETEs the namespace without a body' do
        chef_run
        expect(writes.map { |r| r[:method] }).to eq([:DELETE])
        expect(writes.first[:path]).to eq("nodes/#{NODE_ID}/attributes/custom")
        expect(writes.first[:body]).to be false
      end
    end

    context 'when the namespace is absent' do
      let(:existing) { [api_attr('release', '6.8.0', 'other-ns')] }

      it 'does not DELETE' do
        chef_run
        expect(writes).to be_empty
      end
    end
  end

  context 'namespace is URL-encoded' do
    recipe do
      chef360_nm_attribute_mapping 'my ns/x' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        chef_attrs [{ chef_attr_name: 'kernel/release' }]
      end
    end

    it 'escapes it in the path' do
      chef_run
      expect(writes.first[:path]).to eq("nodes/#{NODE_ID}/attributes/my%20ns%2Fx")
    end
  end

  describe 'why-run mode' do
    it 'does not write' do
      runner = ChefSpec::SoloRunner.new(platform: 'ubuntu', version: '24.04', step_into: ['chef360_nm_attribute_mapping']) do |node|
        node.automatic['kernel'] = { 'release' => '6.8.0' }
      end
      Chef::Config[:why_run] = true
      begin
        runner.converge_block do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
            chef_attrs [{ chef_attr_name: 'kernel/release' }]
          end
        end
      ensure
        Chef::Config[:why_run] = false
      end
      expect(requests.map { |r| r[:method] }).to eq([:GET])
    end
  end

  describe 'validation' do
    %w(agent AWS Enroll gohai AzUrE).each do |ns|
      it "rejects protected namespace #{ns}" do
        expect do
          converge_with do
            chef360_nm_attribute_mapping ns do
              api_url API_URL
              access_key ACCESS
              secret_key SECRET
              node_id NODE_ID
              chef_attrs [{ chef_attr_name: 'kernel/release' }]
            end
          end
        end.to raise_error(Chef::Exceptions::ValidationFailed, /protected namespace/)
        expect(requests).to be_empty
      end
    end

    it 'rejects duplicate attribute names (the API answers HTTP 500 for them)' do
      expect do
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
            chef_attrs [
              { chef_attr_name: 'kernel/release', nm_attr_name: 'Same' },
              { chef_attr_name: 'cpu/total', nm_attr_name: 'same' },
            ]
          end
        end
      end.to raise_error(/Duplicate Chef 360 attribute name\(s\) same/)
      expect(writes).to be_empty
    end

    it 'rejects a malformed node_id' do
      expect do
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id 'not-a-uuid'
            chef_attrs [{ chef_attr_name: 'kernel/release' }]
          end
        end
      end.to raise_error(Chef::Exceptions::ValidationFailed)
      expect(requests).to be_empty
    end

    it 'rejects malformed chef_attrs entries' do
      expect do
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
            chef_attrs [{ nm_attr_name: 'x' }]
          end
        end
      end.to raise_error(Chef::Exceptions::ValidationFailed, /chef_attr_name/)
    end

    it 'raises when chef_attrs is empty for :map' do
      expect do
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
          end
        end
      end.to raise_error(RuntimeError, /at least one entry/)
    end

    it 'raises when the chef attribute is nil/missing' do
      expect do
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
            chef_attrs [{ chef_attr_name: 'does/not/exist' }]
          end
        end
      end.to raise_error(RuntimeError, %r{'does/not/exist' not found or is nil})
      expect(writes).to be_empty
    end

    it 'raises for a malformed node[...] attribute name' do
      expect do
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
            chef_attrs [{ chef_attr_name: "node['bad" }]
          end
        end
      end.to raise_error(RuntimeError, /Invalid chef_attr_name format/)
    end
  end

  describe 'node_guid_path' do
    around do |ex|
      Dir.mktmpdir('guid') do |dir|
        @guid_file = File.join(dir, 'node_guid')
        ex.run
      end
    end

    def run_with_guid_file
      converge_with_path = @guid_file
      converge_with do
        chef360_nm_attribute_mapping 'custom' do
          api_url API_URL
          access_key ACCESS
          secret_key SECRET
          node_guid_path converge_with_path
          chef_attrs [{ chef_attr_name: 'kernel/release' }]
        end
      end
    end

    it 'reads the node id from the file (whitespace stripped)' do
      File.write(@guid_file, "#{NODE_ID}\n")
      run_with_guid_file
      expect(requests.first[:path]).to eq("nodes/#{NODE_ID}")
    end

    it 'raises when the file is missing' do
      expect { run_with_guid_file }.to raise_error(RuntimeError, /Node GUID file not found/)
      expect(requests).to be_empty
    end

    it 'raises when the file is empty' do
      File.write(@guid_file, "  \n")
      expect { run_with_guid_file }.to raise_error(RuntimeError, /Node ID is empty/)
    end

    it 'raises when the file holds a non-UUID' do
      File.write(@guid_file, 'garbage')
      expect { run_with_guid_file }.to raise_error(RuntimeError, /Invalid Node ID format/)
    end
  end

  describe 'API errors' do
    recipe do
      chef360_nm_attribute_mapping 'custom' do
        api_url API_URL
        access_key ACCESS
        secret_key SECRET
        node_id NODE_ID
        chef_attrs [{ chef_attr_name: 'kernel/release' }]
      end
    end

    context 'when the write returns non-2xx' do
      before do
        allow(http).to receive(:request) do |method, path, headers, body|
          requests << { method: method, path: path, headers: headers, body: body }
          raise FakeApiError.new('403', 'forbidden') unless method == :GET

          get_body
        end
      end

      it 'raises with status and body but no secrets' do
        expect { chef_run }.to raise_error(RuntimeError) { |e|
          expect(e.message).to match(%r{PATCH nodes/#{NODE_ID}/attributes/custom failed: HTTP 403 forbidden})
          expect(e.message).not_to include(SECRET)
          expect(e.message).not_to include(ACCESS)
        }
      end
    end

    context 'when the GET returns non-2xx' do
      before do
        allow(http).to receive(:request).and_raise(FakeApiError.new('401', 'unauthorized'))
      end

      it 'raises with the GET status' do
        expect { chef_run }.to raise_error(RuntimeError, %r{GET nodes/#{NODE_ID} failed: HTTP 401 unauthorized})
      end
    end

    context 'when a non-HTTP error occurs' do
      before { allow(http).to receive(:request).and_raise(Errno::ECONNREFUSED) }

      it 're-raises it unchanged' do
        expect { chef_run }.to raise_error(Errno::ECONNREFUSED)
      end
    end
  end

  describe 'logging' do
    it 'never logs api keys' do
      io = StringIO.new
      old = Chef::Log.level
      Chef::Log.init(io)
      Chef::Log.level = :debug
      begin
        converge_with do
          chef360_nm_attribute_mapping 'custom' do
            api_url API_URL
            access_key ACCESS
            secret_key SECRET
            node_id NODE_ID
            chef_attrs [{ chef_attr_name: 'kernel/release' }]
          end
        end
      ensure
        Chef::Log.level = old
      end
      expect(io.string).not_to include(SECRET)
      expect(io.string).not_to include(ACCESS)
    end
  end
end
