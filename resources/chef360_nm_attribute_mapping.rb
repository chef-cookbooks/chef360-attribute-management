# frozen_string_literal: true

# Pushes Chef Infra node / Ohai attributes into a Chef 360 Node Management
# namespace. Authenticates with the api-key / api-secret headers.

provides :chef360_nm_attribute_mapping
unified_mode true

property :nm_namespace, String, name_property: true,
                                callbacks: {
                                  'is a protected namespace (agent, aws, enroll, gohai, azure) and cannot be used' =>
             ->(v) { !%w(agent aws enroll gohai azure).include?(v.to_s.downcase) },
                                }

property :chef_attrs, Array, default: [],
                             callbacks: {
                               'each entry must be a Hash with a String chef_attr_name and an optional String nm_attr_name' =>
             lambda { |attrs|
               attrs.all? do |a|
                 next false unless a.is_a?(Hash)
                 h = a.transform_keys(&:to_s)
                 h['chef_attr_name'].is_a?(String) && !h['chef_attr_name'].strip.empty? &&
                   (h['nm_attr_name'].nil? || (h['nm_attr_name'].is_a?(String) && !h['nm_attr_name'].strip.empty?))
               end
             },
                             }

property :api_url, String, required: true
property :access_key, String, required: true, sensitive: true
property :secret_key, String, required: true, sensitive: true
property :http_method, Symbol, default: :patch, equal_to: [:patch, :put]
property :ssl_verify, [true, false], default: true
property :node_id, String, regex: /\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z/
property :node_guid_path, String,
         default: lazy {
           if platform_family?('windows')
             'C:/hab/svc/node-management-agent/data/node_guid'
           else
             '/hab/svc/node-management-agent/data/node_guid'
           end
         }

action_class do
  # --- node id -----------------------------------------------------------
  def resolved_node_id
    return new_resource.node_id if new_resource.node_id

    path = new_resource.node_guid_path
    raise "Node GUID file not found at #{path}" unless ::File.exist?(path)

    id = ::File.read(path).strip
    raise "Node ID is empty in the file at #{path}" if id.empty?
    unless id.match?(/\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z/)
      raise "Invalid Node ID format in #{path}. Expected UUID format, got: #{id}"
    end

    id
  end

  # --- desired state -----------------------------------------------------
  def desired_attributes
    attrs = build_desired_attributes
    names = attrs.map { |a| a['name'] }
    dupes = names.select { |n| names.count(n) > 1 }.uniq
    unless dupes.empty?
      raise "Duplicate Chef 360 attribute name(s) #{dupes.join(', ')} in namespace '#{new_resource.nm_namespace}'; " \
            'set a unique nm_attr_name on each chef_attrs entry'
    end
    attrs
  end

  def build_desired_attributes
    new_resource.chef_attrs.map do |entry|
      entry = entry.transform_keys(&:to_s)
      chef_name = entry['chef_attr_name']
      path = attribute_path(chef_name)
      value = read_node_value(chef_name, path)
      key = entry['nm_attr_name'] ? entry['nm_attr_name'].downcase : path.last
      { 'name' => key, 'value' => stringify(value) }
    end
  end

  def attribute_path(chef_name)
    if chef_name.start_with?("node['")
      path = chef_name.scan(/\['([^']+)'\]/).flatten
      raise "Invalid chef_attr_name format: #{chef_name}. Expected format: node['attribute_name']" if path.empty?

      path
    else
      chef_name.split('/')
    end
  end

  def read_node_value(chef_name, path)
    value = node.read(*path)
    if value.nil?
      kind = chef_name.start_with?("node['") ? 'Node attribute' : 'Ohai attribute'
      raise "#{kind} '#{chef_name}' not found or is nil"
    end
    value
  end

  def stringify(value)
    value.is_a?(String) ? value : value.to_json
  end

  # --- HTTP --------------------------------------------------------------
  def http_client
    Chef::HTTP::Simple.new(
      "#{new_resource.api_url.chomp('/')}/node/management/v1",
      ssl_verify_mode: new_resource.ssl_verify ? :verify_peer : :verify_none
    )
  end

  def api_headers
    {
      'api-key' => new_resource.access_key,
      'api-secret' => new_resource.secret_key,
      'Accept' => 'application/json',
      'Content-Type' => 'application/json',
    }
  end

  def api_request(method, path, body = false)
    http_client.request(method, path, api_headers, body)
  rescue StandardError => e
    response = e.respond_to?(:response) ? e.response : nil
    raise e unless response

    raise "Chef 360 API #{method} #{path} failed: HTTP #{response.code} #{response.body}"
  end

  def namespace_path(id)
    "nodes/#{id}/attributes/#{ERB::Util.url_encode(new_resource.nm_namespace)}"
  end

  def current_attributes(id)
    data = JSON.parse(api_request(:GET, "nodes/#{id}").to_s)
    # API envelope: {"kind":"object","code":200,"item":{"attributes":[{name,namespace,value}]}}
    attrs = data.dig('item', 'attributes') || []
    attrs.select { |a| a['namespace'] == new_resource.nm_namespace }
  end

  def up_to_date?(current, desired)
    have = current.to_h { |a| [a['name'], a['value']] }
    want = desired.to_h { |a| [a['name'], a['value']] }
    if new_resource.http_method == :put
      have == want
    else
      want.all? { |k, v| have[k] == v }
    end
  end
end

action :map do
  new_resource.nm_namespace # validate namespace before any API call
  raise 'chef_attrs must contain at least one entry' if new_resource.chef_attrs.empty?

  id = resolved_node_id
  desired = desired_attributes
  current = current_attributes(id)

  if up_to_date?(current, desired)
    log "Chef 360 namespace '#{new_resource.nm_namespace}' already up to date" do
      level :debug
    end
  else
    converge_by("#{new_resource.http_method.to_s.upcase} #{desired.size} attribute(s) to Chef 360 namespace '#{new_resource.nm_namespace}'") do
      api_request(new_resource.http_method.to_s.upcase.to_sym, namespace_path(id), desired.to_json)
    end
  end
end

action :remove do
  new_resource.nm_namespace # validate namespace before any API call
  id = resolved_node_id

  if current_attributes(id).empty?
    log "Chef 360 namespace '#{new_resource.nm_namespace}' has no attributes; nothing to remove" do
      level :debug
    end
  else
    converge_by("DELETE Chef 360 namespace '#{new_resource.nm_namespace}'") do
      api_request(:DELETE, namespace_path(id))
    end
  end
end
