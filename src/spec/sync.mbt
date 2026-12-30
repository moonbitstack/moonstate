///|
/// Bind a `moonsync.CancelToken` to this `Run` so cancelling the token (or any ancestor)
/// immediately requests superstep cancellation.
pub fn Run::bind_cancel_token(
  self : Run,
  token : @moonsync.CancelToken,
) -> Unit {
  if token.is_cancelled() {
    self.cancelled.val = true
    return
  }
  token.on_cancel(() => self.cancelled.val = true)
}

///|
/// Superstep synchronization coordinator combining a reusable phase `Barrier`,
/// `Broadcast[Json]` event fan-out, and hierarchical `CancelToken`.
pub struct SuperstepSync {
  barrier : @lock.Barrier
  events : @chan.Broadcast[Json]
  cancel : @moonsync.CancelToken
}

///|
/// Create a `SuperstepSync` for `workers` participants with optional event `replay`.
pub fn SuperstepSync::new(
  workers~ : Int32,
  replay~ : Int32 = 16,
) -> SuperstepSync {
  {
    barrier: @lock.Barrier::new(workers),
    events: @chan.Broadcast::new(64, replay~),
    cancel: @moonsync.CancelToken::new(),
  }
}

///|
/// Arrive at the superstep phase barrier. Returns `true` if the phase completed.
pub fn SuperstepSync::arrive(self : SuperstepSync) -> Bool {
  self.barrier.arrive_and_wait_sync()
}

///|
/// Return the current completed barrier generation.
pub fn SuperstepSync::generation(self : SuperstepSync) -> Int64 {
  self.barrier.generation()
}

///|
/// Publish a superstep telemetry/progress `Json` event to all subscribers.
pub fn SuperstepSync::publish_event(self : SuperstepSync, ev : Json) -> Int64 {
  self.events.send(ev)
}

///|
/// Subscribe to superstep events (receiving up to `replay` recent events).
pub fn SuperstepSync::subscribe(
  self : SuperstepSync,
) -> @chan.BroadcastRx[Json] {
  self.events.subscribe()
}

///|
/// Return the underlying `CancelToken`.
pub fn SuperstepSync::token(self : SuperstepSync) -> @moonsync.CancelToken {
  self.cancel
}

///|
pub impl @moonsync.Closable for SuperstepSync with fn close_sync(self) {
  self.cancel.cancel()
  self.events.close()
}
