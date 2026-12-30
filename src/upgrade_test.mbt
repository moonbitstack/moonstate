///|
test "Payload ClaimCheck and byte_size" {
  let p = @moonstate.Payload::ClaimCheck(
    uri="s3://bucket/obj-1",
    digest="sha256:abc",
    bytes=4096L,
  )
  assert_true(p.is_claim_check())
  assert_eq(p.byte_size(), 4096L)
  let raw = @moonstate.Payload::RawBytes(b"hello")
  assert_true(!raw.is_claim_check())
  assert_eq(raw.byte_size(), 5L)
  let limits = @moonstate.CheckpointLimits::{
    max_payload_bytes: 100L,
    claim_check_threshold_bytes: 10L,
  }
  let ok = try {
    limits.check_payload(p)
    true
  } catch {
    _ => false
  }
  assert_true(!ok)
}

///|
test "Builder::compile refuses dead-end cycles" {
  let b : @moonstate.Builder[Int32, Int32] = @moonstate.Builder::new(
      merge=(s, u) => s + u,
      initial=0,
    )
    .entry("start")
    .node("start", fn(_s, _r) { [] })
    .node("a", fn(_s, _r) { [] })
    .node("b", fn(_s, _r) { [] })
    .node("exit", fn(_s, _r) { [] })
    .edge("start", "a")
    .edge("start", "exit")
    .edge("a", "b")
    .edge("b", "a")
  let caught = try {
    let _ = b.compile("trapped")
    false
  } catch {
    @moonstate.Refused::DeadEndCycle(nodes~) => nodes == ["a", "b"]
    _ => false
  }
  assert_true(caught)
}

///|
test "Decision JSON round-trip and RunConfig merge" {
  let approve : @moonstate.Decision[Int32] = @moonstate.Decision::Approve
  let edit : @moonstate.Decision[Int32] = @moonstate.Decision::Edit(42)
  let reject : @moonstate.Decision[Int32] = @moonstate.Decision::Reject(
    reason="nope",
  )
  let d1 : @moonstate.Decision[Int32] = @moonstate.Decision::from_json(
    approve.to_json(),
  )
  let d2 : @moonstate.Decision[Int32] = @moonstate.Decision::from_json(
    edit.to_json(),
  )
  let d3 : @moonstate.Decision[Int32] = @moonstate.Decision::from_json(
    reject.to_json(),
  )
  assert_true(d1 is Approve)
  assert_true(d2 is Edit(42))
  assert_true(d3 is Reject(reason="nope"))
  let base = @moonstate.RunConfig::preset()
  let merged = base.merge({ ..base, recursion_limit: 50, max_concurrency: 4, })
  assert_eq(merged.recursion_limit, 50)
  assert_eq(merged.max_concurrency, 4)
}

///|
test "Retry skips Refused errors and ErrorClassified maps classes" {
  let r = @moonstate.retry
  assert_true(!r.should_retry(@moonstate.Refused::NoNodes, 0))
  assert_true(!r.should_retry(@moonstate.GraphError::MissingNode(node="x"), 0))
  assert_true(
    r.should_retry(
      @moonstate.GraphError::NodeFailed(node="x", message="boom"),
      0,
    ),
  )
  assert_eq(
    @moonward.ErrorClassified::error_class(@moonstate.Refused::NoExit),
    @moonward.ErrorClass::Refused,
  )
  assert_eq(
    @moonward.ErrorClassified::error_class(
      @moonstate.GraphError::StepLimit(limit=5),
    ),
    @moonward.ErrorClass::Exceeded,
  )
}

///|
async test "Graph::replay_from and diff_snapshots with injected clock" {
  let ticks = Ref(1000L)
  let saver = @moonstate.MemorySaver::new()
  let graph : @moonstate.Graph[Int32, Int32] = @moonstate.Builder::new(
      merge=(s, u) => s + u,
      initial=0,
    )
    .entry("step1")
    .node("step1", fn(_s, _r) { [@moonstate.Step::Write(10)] })
    .node("step2", fn(_s, _r) { [@moonstate.Step::Write(20)] })
    .edge("step1", "step2")
    .compile("replay-test", saver~, clock=fn() {
      ticks.val = ticks.val + 10L
      ticks.val
    })
  let final_state = graph.run(1, thread="t1")
  assert_eq(final_state, 31)
  let hist = graph.history("t1")
  assert_true(hist.length() >= 2)
  assert_true(hist[0].created_at > 1000L)
  let replayed = graph.replay_from(
    thread="t1",
    checkpoint_id=hist[1].id,
    patch=5,
    stop_before=["step2"],
  )
  assert_eq(replayed.next, ["step2"])
  let diff = @moonstate.diff_snapshots(hist[0], replayed)
  assert_true(diff.state_changed)
}
