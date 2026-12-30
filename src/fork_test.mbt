///|
async test "Graph::fork branches from historical checkpoint without mutating source" {
  let saver = @moonstate.MemorySaver::new()
  let b : @moonstate.Builder[Int32, Int32] = @moonstate.Builder::new(
      initial=0,
      merge=(s, u) => s + u,
    )
    .node("a", (_s, _r) => [@moonstate.Step::Write(1)])
    .node("b", (_s, _r) => [@moonstate.Step::Write(10)])
    .entry("a")
    .edge("a", "b")
  let g = b.compile("fork-demo", saver~)
  let final_src = g.run(0, thread="src")
  assert_eq(final_src, 11)
  let src_hist = g.history("src")
  assert_true(src_hist.length() >= 2)
  let cp_id = src_hist[0].id
  let forked = g.fork(
    from_thread="src",
    checkpoint_id=cp_id,
    to_thread="branch",
    patch=100,
  )
  assert_eq(forked.thread, "branch")
  assert_eq(forked.parent, Some(cp_id))
  assert_eq(forked.state, src_hist[0].state + 100)
  let src_hist_after = g.history("src")
  assert_eq(src_hist_after.length(), src_hist.length())
  assert_eq(src_hist_after[src_hist_after.length() - 1].state, 11)
}
