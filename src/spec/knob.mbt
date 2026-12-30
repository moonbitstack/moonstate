///|
/// Workflow runtime limits governing payload size and ClaimCheck offloading.
pub(all) struct CheckpointLimits {
  max_payload_bytes : Int64
  claim_check_threshold_bytes : Int64
}

///|
/// Default checkpoint limits (16 MiB hard cap, 256 KiB ClaimCheck threshold).
pub let default_limits : CheckpointLimits = {
  max_payload_bytes: 16_777_216L,
  claim_check_threshold_bytes: 262_144L,
}

///|
/// Layered runtime configuration for a state graph run.
pub(all) struct RunConfig {
  recursion_limit : Int32
  max_concurrency : Int32
  step_timeout_ms : Int64
  limits : CheckpointLimits
  interrupt_before : Array[String]
  interrupt_after : Array[String]
}

///|
/// Default `RunConfig` aligned with `default_limit` (25 supersteps).
pub fn RunConfig::preset() -> RunConfig {
  {
    recursion_limit: default_limit,
    max_concurrency: 16,
    step_timeout_ms: 0L,
    limits: default_limits,
    interrupt_before: [],
    interrupt_after: [],
  }
}

///|
/// Merge an override `CheckpointLimits` on top of `self` (positive overrides win).
pub fn CheckpointLimits::merge(
  self : CheckpointLimits,
  other : CheckpointLimits,
) -> CheckpointLimits {
  {
    max_payload_bytes: if other.max_payload_bytes > 0L {
      other.max_payload_bytes
    } else {
      self.max_payload_bytes
    },
    claim_check_threshold_bytes: if other.claim_check_threshold_bytes > 0L {
      other.claim_check_threshold_bytes
    } else {
      self.claim_check_threshold_bytes
    },
  }
}

///|
/// Merge an override `RunConfig` on top of `self` using `moonknob::Merge`.
pub fn RunConfig::merge(self : RunConfig, other : RunConfig) -> RunConfig {
  let (resolved, _) = RunConfig::resolve(preset=self, config=other)
  resolved
}

///|
/// Resolve a layered `RunConfig` (`preset` -> `config` -> explicit flat args)
/// using `moonknob::Chain`, returning both the effective config and provenance.
#callsite(autofill(loc))
pub fn RunConfig::resolve(
  preset? : RunConfig,
  config? : RunConfig,
  recursion_limit? : Int32,
  max_concurrency? : Int32,
  step_timeout_ms? : Int64,
  limits? : CheckpointLimits,
  interrupt_before? : Array[String],
  interrupt_after? : Array[String],
  loc~ : SourceLoc,
) -> (RunConfig, @moonknob.Provenance) {
  let base = preset.unwrap_or(RunConfig::preset())
  let mut chain = @moonknob.Chain::of(base, origin=@moonknob.Origin::Preset)
  match config {
    Some(cfg) =>
      chain = chain.layer(@moonknob.Origin::Record("config"), (cur, m, prov) => {
        recursion_limit: m.pick_traced(
          prov,
          "recursion_limit",
          cur.recursion_limit,
          @moonknob.Origin::Preset,
          if cfg.recursion_limit > 0 {
            Some(cfg.recursion_limit)
          } else {
            None
          },
          @moonknob.Origin::Record("config"),
        ),
        max_concurrency: m.pick_traced(
          prov,
          "max_concurrency",
          cur.max_concurrency,
          @moonknob.Origin::Preset,
          if cfg.max_concurrency > 0 {
            Some(cfg.max_concurrency)
          } else {
            None
          },
          @moonknob.Origin::Record("config"),
        ),
        step_timeout_ms: m.pick_traced(
          prov,
          "step_timeout_ms",
          cur.step_timeout_ms,
          @moonknob.Origin::Preset,
          if cfg.step_timeout_ms > 0L {
            Some(cfg.step_timeout_ms)
          } else {
            None
          },
          @moonknob.Origin::Record("config"),
        ),
        limits: cur.limits.merge(cfg.limits),
        interrupt_before: m.pick_list(
          "interrupt_before",
          cur.interrupt_before,
          if cfg.interrupt_before.length() > 0 {
            Some(cfg.interrupt_before)
          } else {
            None
          },
        ),
        interrupt_after: m.pick_list(
          "interrupt_after",
          cur.interrupt_after,
          if cfg.interrupt_after.length() > 0 {
            Some(cfg.interrupt_after)
          } else {
            None
          },
        ),
      })
    None => ()
  }
  let has_flat = recursion_limit is Some(_) ||
    max_concurrency is Some(_) ||
    step_timeout_ms is Some(_) ||
    limits is Some(_) ||
    interrupt_before is Some(_) ||
    interrupt_after is Some(_)
  if has_flat {
    let origin = @moonknob.Origin::here_flat("RunConfig::resolve", loc~)
    chain = chain.layer(origin, (cur, m, prov) => {
      recursion_limit: m.pick_traced(
        prov,
        "recursion_limit",
        cur.recursion_limit,
        @moonknob.Origin::Record("config"),
        recursion_limit,
        origin,
      ),
      max_concurrency: m.pick_traced(
        prov,
        "max_concurrency",
        cur.max_concurrency,
        @moonknob.Origin::Record("config"),
        max_concurrency,
        origin,
      ),
      step_timeout_ms: m.pick_traced(
        prov,
        "step_timeout_ms",
        cur.step_timeout_ms,
        @moonknob.Origin::Record("config"),
        step_timeout_ms,
        origin,
      ),
      limits: match limits {
        Some(l) => cur.limits.merge(l)
        None => cur.limits
      },
      interrupt_before: m.pick_list(
        "interrupt_before",
        cur.interrupt_before,
        interrupt_before,
      ),
      interrupt_after: m.pick_list(
        "interrupt_after",
        cur.interrupt_after,
        interrupt_after,
      ),
    })
  }
  chain.settle(loc~)
}

///|
/// Enforce `max_payload_bytes` against a [`Payload`], raising `GraphError::Backend` on overflow.
pub fn CheckpointLimits::check_payload(
  self : CheckpointLimits,
  payload : Payload,
) -> Unit raise GraphError {
  if payload.byte_size() > self.max_payload_bytes {
    raise GraphError::Backend(
      reason="payload exceeds max_payload_bytes: " +
        payload.byte_size().to_string(),
    )
  }
}
