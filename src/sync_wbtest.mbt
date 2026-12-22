///|
test "Run::bind_cancel_token propagates parent cancellation" {
  let parent = @moonsync.CancelToken::new()
  let child = parent.child()
  let run : Run = {
    thread: "t1",
    step: 0,
    checkpoint: "cp0",
    answer: None,
    store: None,
    saver: None,
    cancelled: { val: false, },
    emit: _ => (),
    writes: [],
  }
  run.bind_cancel_token(child)
  assert_false(run.is_cancelled())
  parent.cancel()
  assert_true(run.is_cancelled())
  let already = @moonsync.CancelToken::new()
  already.cancel()
  let run2 : Run = {
    thread: "t2",
    step: 0,
    checkpoint: "cp1",
    answer: None,
    store: None,
    saver: None,
    cancelled: { val: false, },
    emit: _ => (),
    writes: [],
  }
  run2.bind_cancel_token(already)
  assert_true(run2.is_cancelled())
}

///|
test "SuperstepSync barrier broadcast replay and Closable" {
  let ss = SuperstepSync::new(workers=1, replay=4)
  assert_true(ss.arrive())
  assert_eq(ss.generation(), 1L)
  let rx1 = ss.subscribe()
  let _ = ss.publish_event(Json::number(42.0))
  assert_eq(rx1.try_recv(), Some(Json::number(42.0)))
  let rx2 = ss.subscribe()
  assert_eq(rx2.try_recv(), Some(Json::number(42.0)))
  let child = ss.token().child()
  @moonsync.Closable::close_sync(ss)
  assert_true(child.is_cancelled())
}
