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

  # Runs the block on a dedicated OS thread and returns its result.
  #
  # Cedarling's policy engine (`cedar-policy`) guards evaluation with
  # `stacker::remaining_stack()`. That call misreads Crystal fiber stacks, so
  # any Cedarling call made from a `spawn`ed fiber fails with a
  # `recursion limit reached`/`AuthorizationFailed` error. Calls from the main
  # fiber and from `Thread`s work. Use this helper from fiber-based servers:
  #
  # ```
  # result = Cedarling.on_thread { cedarling.authorize_unsigned(...) }
  # ```
  def self.on_thread(&block : -> T) : T forall T
    channel = Channel(T | Exception).new

    Thread.new do
      begin
        channel.send(block.call)
      rescue error
        channel.send(error)
      end
    end

    case result = channel.receive
    when Exception
      raise result
    else
      result
    end
  end
end
