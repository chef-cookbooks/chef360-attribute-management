# frozen_string_literal: true

# Minimal mock of the Chef 360 Node Management API. Standard library only so it
# runs with the Ruby embedded in Chef Infra Client on Linux and Windows.
#
#   ruby mock_server.rb <data_dir> <port> <node_id>
#
# Files in <data_dir>:
#   credentials.json  { "access_key": ..., "secret_key": ... } (read at start)
#   seed.json      optional initial state: { "<namespace>": [{name:, value:}] }
#   state.json     current state: { "<namespace>": { "<name>": "<value>" } }
#   requests.json  every request received, oldest first (read by InSpec)

require 'socket'
require 'json'
require 'uri'

DATA_DIR, PORT, NODE_ID = ARGV
CREDENTIALS = JSON.parse(File.read(File.join(DATA_DIR, 'credentials.json')))
API_KEY = CREDENTIALS['access_key']
API_SECRET = CREDENTIALS['secret_key']
BASE = "/node/management/v1/nodes/#{NODE_ID}".freeze
STATE_FILE = File.join(DATA_DIR, 'state.json')
REQUESTS_FILE = File.join(DATA_DIR, 'requests.json')
SEED_FILE = File.join(DATA_DIR, 'seed.json')
LOCK = Mutex.new

def load_json(path, default)
  File.exist?(path) ? JSON.parse(File.read(path)) : default
rescue JSON::ParserError
  default
end

def save_json(path, data)
  tmp = "#{path}.tmp"
  File.write(tmp, JSON.pretty_generate(data))
  File.rename(tmp, path)
end

def initial_state
  return load_json(STATE_FILE, {}) if File.exist?(STATE_FILE)

  seed = load_json(SEED_FILE, {})
  seed.transform_values { |attrs| attrs.to_h { |a| [a['name'], a['value']] } }
end

STATE = initial_state
REQUESTS = load_json(REQUESTS_FILE, [])

# The API body is a JSON array of {name:, value:}; also accept {attributes: [...]}.
def body_attributes(body)
  data = JSON.parse(body)
  list = data.is_a?(Hash) ? data['attributes'] : data
  list.is_a?(Array) ? list : nil
rescue JSON::ParserError
  nil
end

def node_json
  attrs = STATE.flat_map do |namespace, values|
    values.map { |name, value| { 'name' => name, 'namespace' => namespace, 'value' => value } }
  end
  { 'kind' => 'object', 'code' => 200, 'item' => { 'id' => NODE_ID, 'attributes' => attrs } }
end

def handle(method, path, query, headers, body)
  return [401, { 'message' => 'invalid api-key / api-secret' }] unless headers['api-key'] == API_KEY && headers['api-secret'] == API_SECRET

  if method == 'GET' && path == BASE
    [200, node_json]
  elsif (m = path.match(%r{\A#{Regexp.escape(BASE)}/attributes/([^/]+)\z}))
    namespace = URI.decode_www_form_component(m[1])
    write_namespace(method, namespace, query, body)
  else
    [404, { 'message' => 'not found' }]
  end
end

def write_namespace(method, namespace, query, body)
  case method
  when 'PATCH', 'PUT'
    attrs = body_attributes(body)
    return [400, { 'message' => 'body must be an array of {name, value}' }] unless attrs
    return [400, { 'message' => 'values must be strings' }] unless attrs.all? { |a| a['value'].is_a?(String) }

    STATE[namespace] = {} if method == 'PUT'
    STATE[namespace] ||= {}
    attrs.each { |a| STATE[namespace][a['name']] = a['value'] }
    [200, { 'kind' => 'attributes', 'code' => 200 }]
  when 'DELETE'
    name = URI.decode_www_form(query.to_s).to_h['name']
    name ? STATE[namespace]&.delete(name) : STATE.delete(namespace)
    [200, { 'kind' => 'attributes', 'code' => 200 }]
  else
    [405, { 'message' => 'method not allowed' }]
  end
end

def read_request(client)
  line = client.gets
  return nil unless line

  method, target, = line.split
  headers = {}
  while (h = client.gets) && h != "\r\n"
    k, v = h.split(':', 2)
    headers[k.strip.downcase] = v.to_s.strip
  end
  body = headers['content-length'] ? client.read(headers['content-length'].to_i).to_s : ''
  path, query = target.split('?', 2)
  [method, path, query, headers, body]
end

def serve(client)
  method, path, query, headers, body = read_request(client)
  return unless method

  LOCK.synchronize do
    status, payload = handle(method, path, query, headers, body)
    REQUESTS << {
      'method' => method, 'path' => path, 'query' => query, 'status' => status, 'body' => body,
      'headers' => headers.slice('api-key', 'api-secret', 'content-type', 'accept')
    }
    save_json(REQUESTS_FILE, REQUESTS)
    save_json(STATE_FILE, STATE)
    json = JSON.generate(payload)
    client.write("HTTP/1.1 #{status} X\r\nContent-Type: application/json\r\nContent-Length: #{json.bytesize}\r\nConnection: close\r\n\r\n#{json}")
  end
ensure
  client.close
end

server = TCPServer.new('127.0.0.1', PORT.to_i)
$stdout.sync = true
puts "chef360 mock API listening on 127.0.0.1:#{PORT}"
loop { Thread.new(server.accept) { |c| serve(c) } }
