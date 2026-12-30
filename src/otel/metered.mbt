///|
/// An executor wrapper that records OpenTelemetry superstep and node metrics
/// via `@moontel/meter.Meter`.
pub struct Metered {
  inner : &@moonstate.Executor
  now : () -> Int64
  supersteps : @meter.Counter
  nodes : @meter.Counter
  retries : @meter.Counter
  failures : @meter.Counter
  duration : @meter.Histogram
}

///|
/// Wrap `inner` so every superstep records execution counts, retries, failures,
/// and duration in nanoseconds using `meter` and the injected `now` clock.
pub fn metered(
  inner : &@moonstate.Executor,
  meter~ : @meter.Meter,
  now~ : () -> Int64,
) -> Metered raise @meter.Refused {
  let supersteps = meter.counter(
    "moonstate.supersteps",
    description="Total supersteps executed",
    unit="1",
  )
  let nodes = meter.counter(
    "moonstate.nodes",
    description="Total node invocations",
    unit="1",
  )
  let retries = meter.counter(
    "moonstate.retries",
    description="Total retried node attempts",
    unit="1",
  )
  let failures = meter.counter(
    "moonstate.failures",
    description="Total failed node attempts",
    unit="1",
  )
  let duration = meter.histogram(
    "moonstate.superstep.duration",
    description="Superstep execution duration",
    unit="ns",
  )
  { inner, now, supersteps, nodes, retries, failures, duration, }
}

///|
pub impl @moonstate.Executor for Metered with fn each(self, works) -> Array[
  @moonstate.Done,
] raise {
  guard works.length() > 0 else { return self.inner.each(works) }
  let start = (self.now)()
  let first = works[0]
  let step_attrs = @meter.Attributes::new(entries=[
    (@semconv.gen_ai_agent_name, @trace.Value::Str(first.graph)),
    (@semconv.gen_ai_conversation_id, @trace.Value::Str(first.thread)),
  ])
  self.supersteps.inc(attributes=step_attrs, at=start)
  for work in works {
    let attrs = @meter.Attributes::new(entries=[
      (@semconv.gen_ai_agent_name, @trace.Value::Str(work.graph)),
      (@semconv.gen_ai_tool_name, @trace.Value::Str(work.node)),
    ])
    self.nodes.inc(attributes=attrs, at=start)
    if work.attempt > 0 {
      self.retries.inc(attributes=attrs, at=start)
    }
  }
  let done = self.inner.each(works)
  let end = (self.now)()
  let elapsed = if end >= start { (end - start).to_double() } else { 0.0 }
  self.duration.record(elapsed, attributes=step_attrs, at=end)
  for i = 0; i < done.length(); i = i + 1 {
    if done[i].error is Some(_) {
      let attrs = @meter.Attributes::new(entries=[
        (@semconv.gen_ai_agent_name, @trace.Value::Str(works[i].graph)),
        (@semconv.gen_ai_tool_name, @trace.Value::Str(works[i].node)),
      ])
      self.failures.inc(attributes=attrs, at=end)
    }
  }
  done
}

///|
pub extend Metered with @moonstate.Executor::{each}
