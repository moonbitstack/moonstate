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
