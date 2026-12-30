///|
/// How often a node is tried before its failure ends the run, and how long to
/// wait between tries. `attempts` counts the first try: `attempts` of 1 means no
/// retry at all.
pub(all) struct Retry {
  attempts : Int32
  delay : Int32
}

///|
/// Three tries with no pause, the default a durable workflow wants for a step
/// that talks to something outside the process.
pub let retry : Retry = { attempts: 3, delay: 0, }

///|
/// Convert this retry policy to a `@moonward.Backoff` with fixed step delay.
pub fn Retry::backoff(self : Retry) -> @moonward.Backoff {
  @moonward.Backoff::new(
    base=@moondate.Span::new(millis=self.delay.to_int64()),
    factor=1.0,
    cap=@moondate.Span::new(millis=self.delay.to_int64()),
    attempts=self.attempts,
    jitter=@moonward.Jitter::Rigid,
  )
}

///|
/// Delay in milliseconds before the given retry attempt, computed via `@moonward.Backoff`.
pub fn Retry::delay_for(self : Retry, attempt : Int32) -> Int32 {
  let span = self.backoff().delay(attempt)
  let ms = (span.total_seconds() * 1000.0 + 0.5).to_int()
  if ms <= 0 {
    0
  } else {
    ms
  }
}

///|
/// Return `true` when `error` should be retried (never retries `Refused`).
pub fn Retry::should_retry(
  self : Retry,
  error : Error,
  attempt : Int32,
) -> Bool {
  if attempt + 1 >= self.attempts {
    return false
  }
  match error {
    Refused::NoNodes
    | Refused::NoEntry
    | Refused::UnknownEntry(..)
    | Refused::DuplicateNode(..)
    | Refused::DanglingEdge(..)
    | Refused::Unreachable(..)
    | Refused::DeadEndCycle(..)
    | Refused::NoExit => false
    GraphError::NotInterrupted(..)
    | GraphError::MissingThread(..)
    | GraphError::MissingNode(..)
    | GraphError::Interrupted(..)
    | GraphError::Cancelled(..) => false
    _ => true
  }
}
