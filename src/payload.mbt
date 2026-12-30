///|
/// Four-state polymorphic checkpoint payload: avoids forcing large binary or
/// in-process tensor states through JSON text encoding, and supports offloading
/// oversized values to an external URI via `ClaimCheck`.
pub(all) enum Payload {
  /// Opaque in-process slot key (zero serialization overhead).
  InMemory(String)
  /// Raw binary bytes.
  RawBytes(Bytes)
  /// `moonfory` binary-encoded frame.
  Fory(Bytes)
  /// Canonical JSON value (compatible with legacy checkpoints).
  Json(Json)
  /// External large-object reference with integrity digest and byte length.
  ClaimCheck(uri~ : String, digest~ : String, bytes~ : Int64)
}

///|
/// Return the approximate byte size of this [`Payload`].
pub fn Payload::byte_size(self : Payload) -> Int64 {
  match self {
    InMemory(_) => 0L
    RawBytes(b) | Fory(b) => b.length().to_int64()
    Json(j) => @moonjson.dumps(j).length().to_int64()
    ClaimCheck(bytes~, ..) => bytes
  }
}

///|
/// Return `true` when this [`Payload`] is an offloaded `ClaimCheck` reference.
pub fn Payload::is_claim_check(self : Payload) -> Bool {
  match self {
    ClaimCheck(..) => true
    _ => false
  }
}

///|
/// Open trait for types that encode and decode directly as a [`Payload`].
pub(open) trait PayloadCodec {
  fn to_payload(Self) -> Payload raise GraphError
  fn from_payload(Payload) -> Self raise GraphError
}

///|
/// Pass-through [`PayloadCodec`] for [`Payload`] itself.
pub impl PayloadCodec for Payload with fn to_payload(self : Payload) -> Payload raise GraphError {
  self
}

///|
/// Pass-through [`PayloadCodec`] for [`Payload`] itself.
pub impl PayloadCodec for Payload with fn from_payload(payload : Payload) -> Payload raise GraphError {
  payload
}

///|
/// Binary [`PayloadCodec`] for raw `Bytes`.
pub impl PayloadCodec for Bytes with fn to_payload(self : Bytes) -> Payload raise GraphError {
  Payload::RawBytes(self)
}

///|
/// Binary [`PayloadCodec`] for raw `Bytes`.
pub impl PayloadCodec for Bytes with fn from_payload(payload : Payload) -> Bytes raise GraphError {
  match payload {
    Payload::RawBytes(b) | Payload::Fory(b) => b
    _ =>
      raise GraphError::Unreadable(
        reason="bytes codec expected RawBytes or Fory payload",
      )
  }
}

///|
/// Bridge any [`PayloadCodec`] implementation into a [`Codec`].
pub fn[T : PayloadCodec] trait_codec() -> Codec[T] {
  Codec::new(encode=value => PayloadCodec::to_payload(value), decode=payload => {
    PayloadCodec::from_payload(payload)
  })
}

///|
/// Open serialization adapter decoupling state graphs from JSON-only storage.
pub struct Codec[T] {
  encode_fn : (T) -> Payload raise GraphError
  decode_fn : (Payload) -> T raise GraphError
}

///|
/// Construct a custom [`Codec`] from encode and decode closures.
pub fn[T] Codec::new(
  encode~ : (T) -> Payload raise GraphError,
  decode~ : (Payload) -> T raise GraphError,
) -> Codec[T] {
  { encode_fn: encode, decode_fn: decode, }
}

///|
/// Encode a typed value into a [`Payload`].
pub fn[T] Codec::encode(self : Codec[T], value : T) -> Payload raise GraphError {
  (self.encode_fn)(value)
}

///|
/// Decode a typed value from a [`Payload`].
pub fn[T] Codec::decode(
  self : Codec[T],
  payload : Payload,
) -> T raise GraphError {
  (self.decode_fn)(payload)
}

///|
/// Default JSON codec bridging any `ToJson`/`FromJson` type to `Payload::Json`.
pub fn[T : @json.ToJson + @json.FromJson] json_codec() -> Codec[T] {
  Codec::new(encode=value => Payload::Json(@json.ToJson::to_json(value)), decode=payload => {
    match payload {
      Payload::Json(j) =>
        @json.from_json(j) catch {
          err =>
            raise GraphError::Unreadable(
              reason="json codec: " + err.to_string(),
            )
        }
      _ =>
        raise GraphError::Unreadable(reason="json codec expected Payload::Json")
    }
  })
}

///|
/// Raw `Bytes` pass-through codec.
pub fn bytes_codec() -> Codec[Bytes] {
  Codec::new(encode=value => Payload::RawBytes(value), decode=payload => {
    match payload {
      Payload::RawBytes(b) | Payload::Fory(b) => b
      _ =>
        raise GraphError::Unreadable(
          reason="bytes codec expected RawBytes or Fory payload",
        )
    }
  })
}

///|
/// Binary `moonfory` codec for compact cross-process checkpoint storage.
pub fn[T : @json.ToJson + @json.FromJson] fory_codec() -> Codec[T] {
  Codec::new(
    encode=value => {
      let text = @moonjson.dumps(@json.ToJson::to_json(value))
      let bytes = @moonfory.dumps(text) catch {
        err =>
          raise GraphError::Backend(reason="fory encode: " + err.to_string())
      }
      Payload::Fory(bytes)
    },
    decode=payload => {
      let bytes = match payload {
        Payload::Fory(b) | Payload::RawBytes(b) => b
        Payload::Json(j) =>
          return @json.from_json(j) catch {
            err =>
              raise GraphError::Unreadable(
                reason="fory json: " + err.to_string(),
              )
          }
        Payload::InMemory(_) | Payload::ClaimCheck(..) =>
          raise GraphError::Unreadable(
            reason="fory codec cannot decode InMemory or ClaimCheck",
          )
      }
      let text : String = @moonfory.loads(bytes) catch {
        err =>
          raise GraphError::Unreadable(reason="fory decode: " + err.to_string())
      }
      let j = @moonjson.loads(text, flavor=@moonjson.strict) catch {
        _ => raise GraphError::Unreadable(reason="fory json: malformed")
      }
      @json.from_json(j) catch {
        err =>
          raise GraphError::Unreadable(reason="fory value: " + err.to_string())
      }
    },
  )
}
