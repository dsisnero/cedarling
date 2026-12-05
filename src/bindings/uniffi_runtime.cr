# Shared UniFFI runtime for Crystal bindings.
#
# This file is emitted verbatim by `uniffi-bindgen-crystal` and is also shipped
# by the `uniffi-bindgen-crystal` shard. It contains only namespace-independent
# pieces: the C ABI structs, call-status constants and the error types raised
# when the Rust side reports a failure.
#
# Namespace-specific pieces (RustBuffer allocation, primitive and compound
# converters, call helpers) are generated into `<namespace>.cr`, because the
# `ffi_<namespace>_*` RustBuffer functions are per crate.

module UniFFI
  VERSION = "0.1.0"

  # `RustCallStatus.code` values.
  CALL_SUCCESS          = 0_i8
  CALL_ERROR            = 1_i8
  CALL_UNEXPECTED_ERROR = 2_i8

  # `RustFuture` poll results.
  RUST_FUTURE_POLL_READY       = 0_i8
  RUST_FUTURE_POLL_MAYBE_READY = 1_i8

  # A buffer allocated by Rust. The holder owns it and must eventually pass it
  # back to one of the `ffi_<namespace>_rustbuffer_*` functions.
  @[Extern]
  struct RustBuffer
    property capacity : UInt64
    property len : UInt64
    property data : Pointer(UInt8)

    def initialize(@capacity : UInt64 = 0_u64, @len : UInt64 = 0_u64, @data : Pointer(UInt8) = Pointer(UInt8).null)
    end

    def self.none : self
      new
    end

    def empty? : Bool
      @len == 0
    end

    def size : Int32
      @len.to_i32
    end

    def to_slice : Bytes
      Slice.new(@data, size)
    end
  end

  # An opaque Rust object reference (`Arc<T>` leaked as a pointer-sized value).
  # Only meaningful to the generated class that wraps the concrete type.
  struct Handle
    getter value : UInt64

    def initialize(@value : UInt64)
    end
  end

  # Borrowed bytes owned by the foreign caller. Only valid for the duration of
  # the call it was passed to.
  @[Extern]
  struct ForeignBytes
    property len : Int32
    property data : Pointer(UInt8)

    def initialize(@len : Int32 = 0, @data : Pointer(UInt8) = Pointer(UInt8).null)
    end

    def self.new(bytes : Bytes) : self
      new(bytes.size, bytes.to_unsafe)
    end
  end

  # Out-parameter used by every UniFFI scaffolding function.
  @[Extern]
  struct RustCallStatus
    property code : Int8
    property error_buf : RustBuffer

    def initialize(@code : Int8 = 0_i8, @error_buf : RustBuffer = RustBuffer.new)
    end
  end

  # Rust panicked. `message` is the panic payload when Rust could serialize it.
  class InternalError < Exception
  end

  # The compiled library does not match the bindings that were generated
  # (contract version or a function checksum differs).
  class ContractMismatchError < Exception
  end

  # A checksum recorded in the bindings does not match the compiled library.
  class ChecksumMismatchError < ContractMismatchError
  end

  # The Rust side returned a call status code that this runtime does not know.
  class UnexpectedCallStatusError < Exception
    getter code : Int8

    def initialize(@code : Int8)
      super("unexpected RustCallStatus code: #{@code}")
    end
  end

  # An expected error was returned but the caller did not provide a converter.
  class UnexpectedErrorBuffer < Exception
  end

  # The object handle has already been closed.
  class ObjectClosedError < Exception
    def initialize(message = "the Rust object has already been closed")
      super(message)
    end
  end

  # A callback handle was not found in the foreign handle map.
  class UnknownHandleError < Exception
    getter handle : UInt64

    def initialize(@handle : UInt64)
      super("unknown foreign object handle: #{@handle}")
    end
  end

  # Maps opaque handles owned by Rust to foreign objects.
  #
  # Handles are odd numbers so they can never collide with the pointer-valued
  # handles Rust uses for its own objects. The map keeps a strong reference to
  # every object so it cannot be collected while Rust still holds a handle.
  class HandleMap(T)
    def initialize
      @mutex = Mutex.new
      @objects = Hash(UInt64, NamedTuple(object: T, refcount: Int32)).new
      @next = Atomic(UInt64).new(1_u64)
    end

    def size : Int32
      @mutex.synchronize { @objects.size }
    end

    # Store `object` and transfer one reference to the caller (usually Rust).
    def insert(object : T) : UInt64
      handle = @next.add(2_u64)
      @mutex.synchronize { @objects[handle] = {object: object, refcount: 1} }
      handle
    end

    def get(handle : UInt64) : T
      entry = @mutex.synchronize { @objects[handle]? }
      entry ? entry[:object] : raise UnknownHandleError.new(handle)
    end

    # Increment the reference count, mirroring `Arc::clone` on the Rust side.
    def clone(handle : UInt64) : UInt64
      @mutex.synchronize do
        entry = @objects[handle]?
        raise UnknownHandleError.new(handle) unless entry
        @objects[handle] = {object: entry[:object], refcount: entry[:refcount] + 1}
      end
      handle
    end

    # Drop one reference, removing the object when the last one goes away.
    def free(handle : UInt64) : Nil
      @mutex.synchronize do
        entry = @objects[handle]?
        next unless entry
        if entry[:refcount] <= 1
          @objects.delete(handle)
        else
          @objects[handle] = {object: entry[:object], refcount: entry[:refcount] - 1}
        end
      end
    end
  end

  # Used by async bindings when a Rust future is cancelled.
  class CancelledError < Exception
  end

  # Bridging Rust futures to Crystal fibers.
  #
  # Rust may invoke the poll continuation from any OS thread. Crystal fibers
  # cannot be resumed from a foreign thread, so the continuation only performs a
  # single `write(2)` to a pipe; a pump fiber wakes the waiting channel.
  class AsyncRuntime
    @write_fd : Int32
    @mutex : Mutex
    @waiters : Hash(UInt64, Channel(Int8))
    @next : Atomic(UInt64)

    @@instance : self?

    def self.instance : self
      @@instance ||= new
    end

    def initialize
      @read, @write = IO.pipe(read_blocking: false, write_blocking: false)
      @write_fd = @write.as(IO::FileDescriptor).fd
      @mutex = Mutex.new
      @waiters = {} of UInt64 => Channel(Int8)
      @next = Atomic(UInt64).new(0_u64)
      spawn { pump }
    end

    # Register a waiter; ids are even so the ready flag fits in the low bit.
    def register : {UInt64, Channel(Int8)}
      id = @next.add(2_u64) + 2_u64
      channel = Channel(Int8).new(1)
      @mutex.synchronize { @waiters[id] = channel }
      {id, channel}
    end

    def unregister(id : UInt64) : Nil
      @mutex.synchronize { @waiters.delete(id) }
    end

    # Called from the Rust executor thread: no allocation, no Crystal locks.
    def self.notify(callback_data : UInt64, poll_result : Int8) : Nil
      word = callback_data | (poll_result == RUST_FUTURE_POLL_READY ? 1_u64 : 0_u64)
      instance.write_word(word)
    end

    def write_word(word : UInt64) : Nil
      LibC.write(@write_fd, pointerof(word).as(Void*), 8)
    end

    private def pump
      buffer = Bytes.new(8)
      loop do
        @read.read_fully(buffer)
        word = IO::ByteFormat::SystemEndian.decode(UInt64, buffer)
        id = word & ~1_u64
        ready = (word & 1_u64) == 1_u64
        channel = @mutex.synchronize { @waiters[id]? }
        channel.send(ready ? RUST_FUTURE_POLL_READY : RUST_FUTURE_POLL_MAYBE_READY) if channel
      end
    rescue
      # The runtime lives for the process lifetime; a read error means shutdown.
    end
  end

  # Tracks foreign futures that Rust is awaiting.
  #
  # Rust receives a dropped-callback struct with one of these handles. If it
  # drops the future before completion, the callback marks it cancelled so the
  # Crystal fiber skips the completion callback.
  class ForeignFutures
    # Completer pointer + opaque callback data handed to us by Rust.
    #
    # The state is rooted here until the Crystal fiber completes or Rust drops
    # the future (the dropped callback), whichever happens first.
    record State, completer : Void*, callback_data : UInt64

    @@instance : self?

    def self.instance : self
      @@instance ||= new
    end

    def initialize
      @mutex = Mutex.new
      @states = {} of UInt64 => State
      @next = Atomic(UInt64).new(0_u64)
    end

    def size : Int32
      @mutex.synchronize { @states.size }
    end

    def register(completer : Void*, callback_data : UInt64) : UInt64
      handle = @next.add(2_u64) + 2_u64
      @mutex.synchronize { @states[handle] = State.new(completer, callback_data) }
      handle
    end

    # Called by Rust when it drops the future before completion.
    def cancel(handle : UInt64) : Nil
      @mutex.synchronize { @states.delete(handle) }
    end

    # Remove and return the state from the completing fiber; nil when Rust
    # already cancelled, in which case the result must be discarded.
    def take(handle : UInt64) : State?
      @mutex.synchronize { @states.delete(handle) }
    end
  end

  FOREIGN_FUTURE_DROPPED_CALLBACK = ->(handle : UInt64) {
    ForeignFutures.instance.cancel(handle)
  }

  # Continuation passed to `ffi_<ns>_rust_future_poll_*`.
  #
  # It must stay capture-free: Crystal passes only the function pointer across
  # the C ABI, so a closure environment would be lost.
  RUST_FUTURE_CONTINUATION = ->(callback_data : UInt64, poll_result : Int8) {
    AsyncRuntime.notify(callback_data, poll_result)
  }

  # Lift the panic message Rust stored in an error buffer.
  #
  # The buffer itself is freed by the namespace-specific call helper, which
  # owns the `ffi_<namespace>_rustbuffer_free` function.
  def self.panic_message(buf : RustBuffer) : String
    return "Rust panicked while handling a Rust panic" if buf.len == 0

    String.new(buf.data, buf.size)
  end

  # Convert a status code into an exception, if it represents a failure.
  #
  # `error_lifter` receives the serialized error buffer, which it must free.
  def self.check_rust_call(status : RustCallStatus, error_lifter : Proc(RustBuffer, Exception)? = nil) : Nil
    case status.code
    when CALL_SUCCESS
      nil
    when CALL_ERROR
      if lifter = error_lifter
        raise lifter.call(status.error_buf)
      else
        raise UnexpectedErrorBuffer.new("call returned an error but no error converter was provided")
      end
    when CALL_UNEXPECTED_ERROR
      raise InternalError.new(panic_message(status.error_buf))
    else
      raise UnexpectedCallStatusError.new(status.code)
    end
  end

  # Remove `size` bytes from the front of `bytes`, returning the remainder.
  def self.drop(bytes : Bytes, size : Int32) : Bytes
    bytes[size, bytes.size - size]? || Bytes.empty
  end
end
