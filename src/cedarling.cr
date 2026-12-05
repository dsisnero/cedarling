require "./bindings/cedarling_uniffi"

# Crystal bindings for the [Cedarling](https://docs.jans.io/head/cedarling/)
# policy decision point.
#
# The UniFFI-generated API lives in `CedarlingUniffi`; this module re-exports the
# constructors and the most common types so the shard reads naturally:
#
# ```
# require "cedarling"
#
# cedarling = Cedarling.load_from_json(config_json)
# result = cedarling.authorize_unsigned(principal, action, resource, context)
# result.decision
# ```
module Cedarling
  VERSION = "0.1.0"

  # The generated UniFFI namespace (all records, enums, errors and objects).
  alias Api = CedarlingUniffi

  # Common generated types.
  alias CedarlingError = CedarlingUniffi::CedarlingError
  alias EntityData = CedarlingUniffi::EntityData
  alias JsonValue = CedarlingUniffi::JsonValue
  alias AuthorizeResult = CedarlingUniffi::AuthorizeResult
  alias AuthorizeOptions = CedarlingUniffi::AuthorizeOptions
  alias BatchItem = CedarlingUniffi::BatchItem
  alias TokenInput = CedarlingUniffi::TokenInput

  # Loads a Cedarling instance from a JSON configuration.
  def self.load_from_json(config : String) : CedarlingUniffi::Cedarling
    CedarlingUniffi::Cedarling.load_from_json(config)
  end

  # Loads a Cedarling instance from a configuration file.
  def self.load_from_file(path : String) : CedarlingUniffi::Cedarling
    CedarlingUniffi::Cedarling.load_from_file(path)
  end

  # Loads a Cedarling instance from a bootstrap JSON string plus the raw bytes
  # of a Cedar archive (`.cjar`), for hosts that cannot pass a policy store path.
  def self.load_from_json_with_archive_bytes(
    config : String,
    archive_bytes : Bytes,
  ) : CedarlingUniffi::Cedarling
    CedarlingUniffi::Cedarling.load_from_json_with_archive_bytes(config, archive_bytes)
  end
end
