require "./spec_helper"

private def resource_json : String
  <<-JSON
  {
    "cedar_entity_mapping": { "entity_type": "Jans::Issue", "id": "some_id" },
    "app_id": "admin_ui_id",
    "name": "My App",
    "permission": "view_clients",
    "sub": "qzxn1Scrb9lWtGxVedMCky-Ql_ILspZaQA6fyuYktw0"
  }
  JSON
end

private def principal_json : String
  <<-JSON
  {
    "cedar_entity_mapping": {
      "entity_type": "Jans::TestPrincipal1",
      "id": "qzxn1Scrb9lWtGxVedMCky-Ql_ILspZaQA6fyuYktw0"
    },
    "is_ok": true
  }
  JSON
end

private def authorize(cedarling : CedarlingUniffi::Cedarling) : Cedarling::AuthorizeResult
  cedarling.authorize_unsigned(
    Cedarling::EntityData.from_json(principal_json),
    %(Jans::Action::"UpdateTestPrincipal"),
    Cedarling::EntityData.from_json(resource_json),
    Cedarling::JsonValue.new("{}"),
  )
end

describe Cedarling do
  it "has a version" do
    Cedarling::VERSION.should eq "0.1.0"
  end

  it "matches the compiled library contract and checksums" do
    CedarlingUniffi.check_contract_version
    CedarlingUniffi.check_api_checksums
  end

  it "loads from JSON and allows a matching unsigned request" do
    cedarling = Cedarling.load_from_json(cedarling_config)
    begin
      result = authorize(cedarling)
      result.decision.should be_true
      result.request_id.should_not be_empty
    ensure
      cedarling.close
    end
  end

  it "loads from a configuration file" do
    config = cedarling_config
    File.tempfile("cedarling", ".json") do |file|
      file.print(config)
      file.flush
      cedarling = Cedarling.load_from_file(file.path)
      begin
        authorize(cedarling).decision.should be_true
      ensure
        cedarling.close
      end
    end
  end

  it "records and retrieves logs in memory" do
    cedarling = Cedarling.load_from_json(cedarling_config("memory"))
    begin
      authorize(cedarling)

      ids = cedarling.get_log_ids
      ids.should_not be_empty

      log = cedarling.get_log_by_id(ids.first)
      JSON.parse(log).should be_a(JSON::Any)

      cedarling.pop_logs.should_not be_empty
    ensure
      cedarling.close
    end
  end

  it "raises CedarlingError for an invalid configuration" do
    expect_raises(Cedarling::CedarlingError) do
      Cedarling.load_from_json("{}")
    end
  end

  it "runs Cedarling on a thread for fiber-based servers" do
    cedarling = Cedarling.load_from_json(cedarling_config)
    begin
      decision = Channel(Bool).new
      spawn do
        decision.send(Cedarling.on_thread { authorize(cedarling).decision })
      end
      decision.receive.should be_true
    ensure
      cedarling.close
    end
  end
end
