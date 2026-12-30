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
/// Merge an override `RunConfig` on top of `self` (positive numeric overrides win).
pub fn RunConfig::merge(self : RunConfig, other : RunConfig) -> RunConfig {
  {
    recursion_limit: if other.recursion_limit > 0 {
      other.recursion_limit
    } else {
      self.recursion_limit
    },
    max_concurrency: if other.max_concurrency > 0 {
      other.max_concurrency
    } else {
      self.max_concurrency
    },
    step_timeout_ms: if other.step_timeout_ms > 0L {
      other.step_timeout_ms
    } else {
      self.step_timeout_ms
    },
    limits: {
      max_payload_bytes: if other.limits.max_payload_bytes > 0L {
        other.limits.max_payload_bytes
      } else {
        self.limits.max_payload_bytes
      },
      claim_check_threshold_bytes: if other.limits.claim_check_threshold_bytes >
        0L {
        other.limits.claim_check_threshold_bytes
      } else {
        self.limits.claim_check_threshold_bytes
      },
    },
    interrupt_before: if other.interrupt_before.length() > 0 {
      other.interrupt_before
    } else {
      self.interrupt_before
    },
    interrupt_after: if other.interrupt_after.length() > 0 {
      other.interrupt_after
    } else {
      self.interrupt_after
    },
  }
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
