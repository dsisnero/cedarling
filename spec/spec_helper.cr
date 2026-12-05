require "spec"
require "json"
require "../src/cedarling"

# Builds a bootstrap config with paths pointing at this shard's fixtures.
def cedarling_config(log_type : String = "memory") : String
  config = JSON.parse(File.read(File.join(__DIR__, "fixtures", "bootstrap.json"))).as_h
  config["CEDARLING_LOG_TYPE"] = JSON::Any.new(log_type)
  config["CEDARLING_POLICY_STORE_LOCAL_FN"] =
    JSON::Any.new(File.join(__DIR__, "fixtures", "policy-store.yaml"))
  config.to_json
end

def cedarling_fixture(name : String) : String
  File.read(File.join(__DIR__, "fixtures", name))
end
