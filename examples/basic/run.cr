# Run from the repository root:
#
#   CRYSTAL_LIBRARY_PATH=/path/to/target/release \
#   DYLD_LIBRARY_PATH=/path/to/target/release \
#   crystal run examples/basic/run.cr
require "json"
require "../../src/cedarling"

config = JSON.parse(File.read(File.join(__DIR__, "bootstrap.json"))).as_h
config["CEDARLING_POLICY_STORE_LOCAL_FN"] =
  JSON::Any.new(File.join(__DIR__, "policy-store"))

cedarling = Cedarling.load_from_json(config.to_json)

begin
  issue = Cedarling::EntityData.from_json(<<-JSON)
  {
    "cedar_entity_mapping": { "entity_type": "Jans::Issue", "id": "ticket-10101" },
    "sub": "alice",
    "app_id": "admin_ui",
    "name": "Printer on fire",
    "permission": "view_clients"
  }
  JSON

  alice = Cedarling::EntityData.from_json(<<-JSON)
  {
    "cedar_entity_mapping": { "entity_type": "Jans::TestPrincipal", "id": "alice" },
    "sub": "alice",
    "is_ok": true
  }
  JSON

  bob = Cedarling::EntityData.from_json(<<-JSON)
  {
    "cedar_entity_mapping": { "entity_type": "Jans::TestPrincipal", "id": "bob" },
    "sub": "bob",
    "is_ok": true
  }
  JSON

  action = %(Jans::Action::"UpdateTestPrincipal")
  context = Cedarling::JsonValue.new("{}")

  [{"alice", alice}, {"bob", bob}].each do |name, principal|
    result = cedarling.authorize_unsigned(principal, action, issue, context)
    puts "#{name}: decision=#{result.decision} request_id=#{result.request_id}"
  end
ensure
  cedarling.close
end
