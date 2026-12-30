///|
test "Payload and codecs round-trip Json, Bytes, and Fory" {
  let jc : @moonstate.Codec[Int32] = @moonstate.json_codec()
  let jp = jc.encode(42)
  assert_true(jp is @moonstate.Payload::Json(_))
  assert_eq(jc.decode(jp), 42)

  let bc = @moonstate.bytes_codec()
  let raw = b"\x01\x02\x03\x04"
  let bp = bc.encode(raw)
  assert_true(bp is @moonstate.Payload::RawBytes(_))
  assert_eq(bc.decode(bp), raw)

  let fc : @moonstate.Codec[String] = @moonstate.fory_codec()
  let fp = fc.encode("checkpoint-data")
  assert_true(fp is @moonstate.Payload::Fory(_))
  assert_eq(fc.decode(fp), "checkpoint-data")
}

///|
test "Channel algebras enforce LastValue exclusivity, BinOp, Topic, Ephemeral" {
  let lv : @moonstate.LastValue[Int32] = @moonstate.LastValue::new()
  lv.write(10)
  assert_eq(lv.get(), Some(10))
  let double_write : Result[Unit, @moonstate.GraphError] = Ok(lv.write(20)) catch {
    e => Err(e)
  }
  assert_true(double_write is Err(@moonstate.GraphError::NodeFailed(..)))
  lv.finish_step()
  lv.write(30)
  assert_eq(lv.get(), Some(30))

  let bo = @moonstate.BinOp::new(0, (a, b) => a + b)
  bo.write(3)
  bo.write(7)
  assert_eq(bo.get(), 10)

  let topic : @moonstate.Topic[String] = @moonstate.Topic::new(accumulate=false)
  topic.publish("a")
  topic.publish("b")
  assert_eq(topic.items(), ["a", "b"])
  topic.finish_step()
  assert_eq(topic.items(), [])

  let eph : @moonstate.Ephemeral[Int32] = @moonstate.Ephemeral::new()
  eph.set(99)
  assert_eq(eph.get(), Some(99))
  eph.finish_step()
  assert_eq(eph.get(), None)
}

///|
test "Builder::dead_end_cycles detects trapped cycles and accepts exiting graphs" {
  let b1 : @moonstate.Builder[Int32, Int32] = @moonstate.Builder::new(
      initial=0,
      merge=(s, u) => s + u,
    )
    .node("start", (_s, _r) => [@moonstate.Step::Write(1)])
    .node("a", (_s, _r) => [@moonstate.Step::Write(1)])
    .node("b", (_s, _r) => [@moonstate.Step::Write(1)])
    .node("done", (_s, _r) => [])
    .edge("start", "done")
    .edge("start", "a")
    .edge("a", "b")
    .edge("b", "a")
  assert_eq(b1.dead_end_cycles(), ["a", "b"])

  let b2 : @moonstate.Builder[Int32, Int32] = @moonstate.Builder::new(
      initial=0,
      merge=(s, u) => s + u,
    )
    .node("a", (_s, _r) => [@moonstate.Step::Write(1)])
    .node("b", (_s, _r) => [@moonstate.Step::Write(1)])
    .edge("a", "b")
  assert_eq(b2.dead_end_cycles(), [])
}

///|
test "CachePolicy caches hits and expires entries after TTL" {
  let cache : @moonstate.CachePolicy[String, Int32] = @moonstate.CachePolicy::new(
    ttl_ms=100L,
  )
  let v1 = cache.get_or_compute("k", 1000L, () => 11)
  let v2 = cache.get_or_compute("k", 1050L, () => 22)
  let v3 = cache.get_or_compute("k", 1100L, () => 33)
  assert_eq(v1, 11)
  assert_eq(v2, 11)
  assert_eq(v3, 33)
  assert_eq(cache.hits(), 1)
  assert_eq(cache.misses(), 2)
  cache.clear()
  assert_eq(cache.hits(), 0)
  assert_eq(cache.misses(), 0)
}

///|
struct CustomTag(Int32)

///|
impl @moonstate.PayloadCodec for CustomTag with fn to_payload(self) -> @moonstate.Payload raise @moonstate.GraphError {
  let CustomTag(v) = self
  @moonstate.Payload::InMemory("tag:" + v.to_string())
}

///|
impl @moonstate.PayloadCodec for CustomTag with fn from_payload(payload) -> CustomTag raise @moonstate.GraphError {
  match payload {
    @moonstate.Payload::InMemory(s) =>
      if s == "tag:77" {
        CustomTag(77)
      } else {
        raise @moonstate.GraphError::Unreadable(reason="bad tag value")
      }
    _ => raise @moonstate.GraphError::Unreadable(reason="expected InMemory")
  }
}

///|
test "PayloadCodec open trait supports custom and built-in types" {
  let c : @moonstate.Codec[CustomTag] = @moonstate.trait_codec()
  let p = c.encode(CustomTag(77))
  assert_true(p is @moonstate.Payload::InMemory("tag:77"))
  let CustomTag(decoded) = c.decode(p)
  assert_eq(decoded, 77)

  let bc : @moonstate.Codec[Bytes] = @moonstate.trait_codec()
  assert_eq(bc.decode(bc.encode(b"\x09\x0a")), b"\x09\x0a")
}

///|
test "RunConfig::resolve tracks moonknob provenance across layers" {
  let base = @moonstate.RunConfig::preset()
  let layer = @moonstate.RunConfig::{
    ..base,
    recursion_limit: 50,
    max_concurrency: 8,
  }
  let (cfg, prov) = @moonstate.RunConfig::resolve(
    preset=base,
    config=layer,
    max_concurrency=4,
  )
  assert_eq(cfg.recursion_limit, 50)
  assert_eq(cfg.max_concurrency, 4)
  assert_true(prov.contains("recursion_limit"))
  assert_true(prov.contains("max_concurrency"))
}
