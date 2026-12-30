// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub fn superstep_strictly_increasing(
  step : Int32,
) -> Int32 where {
  proof_require: step >= 0 && step < 2147483647,
  proof_ensure: res => res == step + 1 && res > step,
} {
  step + 1
}

///|
pub fn recursion_limit_halts(
  step : Int32,
  max_steps : Int32,
  has_frontier : Bool,
) -> Bool where {
  proof_require: step >= max_steps && max_steps >= 0,
  proof_ensure: res => !res,
} {
  if step >= max_steps {
    false
  } else {
    has_frontier
  }
}

///|
pub fn checkpoint_parent_chain_ordered(
  parent_seq : Int32,
) -> Int32 where {
  proof_require: parent_seq >= 0 && parent_seq < 2147483647,
  proof_ensure: res => res == parent_seq + 1 && res > parent_seq,
} {
  parent_seq + 1
}

///|
pub fn interrupt_blocks_commit(
  interrupted : Bool,
  valid_state : Bool,
) -> Bool where {
  proof_require: interrupted,
  proof_ensure: res => !res,
} {
  !interrupted && valid_state
}

///|
pub fn last_value_write_exclusive(
  existing_writes : Int32,
) -> Bool where {
  proof_require: existing_writes >= 0 && existing_writes <= 1000,
  proof_ensure: res => res == (existing_writes == 0),
} {
  existing_writes == 0
}

///|
pub fn fork_prefix_immutable(
  src_len : Int32,
  fork_idx : Int32,
) -> Int32 where {
  proof_require: src_len >= 1 &&
  fork_idx >= 0 &&
  fork_idx < src_len &&
  src_len <= 100000,
  proof_ensure: res => res == fork_idx + 1 && res <= src_len,
} {
  fork_idx + 1
}

///|
pub fn send_fanout_covered(
  total : Int32,
  completed : Int32,
) -> Bool where {
  proof_require: total >= 0 &&
  completed >= 0 &&
  completed <= total &&
  total <= 100000,
  proof_ensure: res => res == (completed == total),
} {
  completed == total
}

///|
pub fn send_slot_order_deterministic(
  slot_a : Int32,
  slot_b : Int32,
) -> Bool where {
  proof_require: slot_a >= 0 && slot_b >= 0 && slot_a < slot_b,
  proof_ensure: res => res,
} {
  slot_a < slot_b
}

///|
pub fn claim_check_threshold_conserved(
  size : Int32,
  threshold : Int32,
) -> Bool where {
  proof_require: size >= 0 && threshold >= 0 && size > threshold,
  proof_ensure: res => res,
} {
  size > threshold
}

///|
pub fn hitl_completed_node_idempotent(
  runs_before : Int32,
  replayed : Bool,
) -> Int32 where {
  proof_require: runs_before == 1 && replayed,
  proof_ensure: res => res == 1,
} {
  if replayed {
    runs_before
  } else {
    runs_before + 1
  }
}

///|
pub fn crdt_merge_commutative_count(
  a : Int32,
  b : Int32,
) -> Bool where {
  proof_require: a >= 0 && b >= 0 && a <= 100000 && b <= 100000,
  proof_ensure: res => res,
} {
  a + b == b + a
}

///|
pub fn knob_limit_monotone(
  preset : Int32,
  override_val : Int32,
) -> Int32 where {
  proof_require: preset > 0 && override_val > 0,
  proof_ensure: res => res == override_val,
} {
  if override_val > 0 {
    override_val
  } else {
    preset
  }
}

///|
pub fn cache_ttl_valid(
  now_ms : Int32,
  stored_ms : Int32,
  ttl_ms : Int32,
) -> Bool where {
  proof_require: now_ms >= stored_ms &&
  stored_ms >= 0 &&
  ttl_ms > 0 &&
  now_ms - stored_ms < ttl_ms,
  proof_ensure: res => res,
} {
  now_ms - stored_ms < ttl_ms
}
