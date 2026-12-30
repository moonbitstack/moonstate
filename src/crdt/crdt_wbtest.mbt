///|
fn sample_cp(
  thread : String,
  id : String,
  parent : String?,
  seq : Int32,
  step : Int32,
  state : Json,
) -> @moonstate.Checkpoint {
  {
    thread,
    id,
    parent,
    seq,
    step,
    state,
    pending: [],
    interrupt: None,
    created_at: seq.to_int64(),
    writes: None,
  }
}

///|
async test "CrdtSaver merges disjoint concurrent writes bidirectionally" {
  let mut t1 = 10UL
  let mut t2 = 10UL
  let a = CrdtSaver::new(replica="node-a", clock=() => {
    t1 = t1 + 1UL
    t1
  })
  let b = CrdtSaver::new(replica="node-b", clock=() => {
    t2 = t2 + 1UL
    t2
  })
  let root = sample_cp("t1", "cp-0", None, 0, 0, Json::object({ "v": 0 }))
  a.put(root)
  b.sync_from(a)

  a.put(sample_cp("t1", "cp-a", Some("cp-0"), 1, 1, Json::object({ "v": 1 })))
  a.put_writes("t1", "cp-a", "task-a", [Json::string("ok-a")])
  b.put(sample_cp("t1", "cp-b", Some("cp-0"), 2, 1, Json::object({ "v": 2 })))
  b.put_writes("t1", "cp-b", "task-b", [Json::string("ok-b")])

  a.sync_from(b)
  b.sync_from(a)

  let list_a = a.list("t1")
  let list_b = b.list("t1")
  assert_eq(list_a.length(), 3)
  assert_eq(list_b.length(), 3)
  assert_eq(a.version().get(a.replica()), b.version().get(a.replica()))
  assert_eq(a.version().get(b.replica()), b.version().get(b.replica()))

  let latest_a = a.get("t1").unwrap()
  let latest_b = b.get("t1").unwrap()
  assert_eq(latest_a.id, "cp-b")
  assert_eq(latest_b.id, "cp-b")
  assert_eq(a.get("t1", id="cp-a").unwrap().writes.unwrap().length(), 1)
  assert_eq(b.get("t1", id="cp-a").unwrap().writes.unwrap().length(), 1)
}

///|
async test "CrdtSaver delete removes thread checkpoints and writes" {
  let mut t = 1UL
  let s = CrdtSaver::new(replica="r1", clock=() => {
    t = t + 1UL
    t
  })
  s.put(sample_cp("t1", "cp-1", None, 1, 1, Json::null()))
  s.put_writes("t1", "cp-1", "n1", [Json::number(1.0)])
  s.delete("t1")
  assert_true(s.get("t1") is None)
  assert_eq(s.list("t1").length(), 0)
}

///|
async test "CrdtStore merges disjoint namespaces and supports search filter" {
  let mut t1 = 1UL
  let mut t2 = 1UL
  let a = CrdtStore::new(replica="r-a", clock=() => {
    t1 = t1 + 1UL
    t1
  })
  let b = CrdtStore::new(replica="r-b", clock=() => {
    t2 = t2 + 1UL
    t2
  })
  a.put(["mem", "a"], "k1", Json::object({ "role": "user", "text": "alpha" }))
  b.put(["mem", "b"], "k2", Json::object({ "role": "sys", "text": "beta" }))

  a.sync_from(b)
  b.sync_from(a)

  assert_eq(a.search(["mem"]).length(), 2)
  assert_eq(b.search(["mem"]).length(), 2)
  assert_eq(
    a.search(["mem"], filter={ "role": Json::string("sys") }).length(),
    1,
  )
  assert_eq(b.search(["mem"], query="alpha").length(), 1)
  assert_eq(a.version().get(b.replica()), b.version().get(b.replica()))
}
