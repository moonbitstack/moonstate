///|
/// Single-writer state channel: rejects concurrent writes within the same
/// superstep so conflicting parallel branches fail deterministically.
pub struct LastValue[T] {
  mut current : T?
  mut step_writes : Int32
}

///|
/// Create an empty [`LastValue`] channel.
pub fn[T] LastValue::new(initial? : T) -> LastValue[T] {
  { current: initial, step_writes: 0, }
}

///|
/// Write a value during the current superstep; raises `NodeFailed` on a second
/// write before [`LastValue::finish_step`] is called.
pub fn[T] LastValue::write(
  self : LastValue[T],
  value : T,
) -> Unit raise GraphError {
  if self.step_writes >= 1 {
    raise GraphError::NodeFailed(
      node="LastValue",
      message="concurrent double write in same superstep",
    )
  }
  self.current = Some(value)
  self.step_writes = self.step_writes + 1
}

///|
/// Read the current channel value, if any.
pub fn[T] LastValue::get(self : LastValue[T]) -> T? {
  self.current
}

///|
/// Reset the per-superstep write counter at superstep boundary.
pub fn[T] LastValue::finish_step(self : LastValue[T]) -> Unit {
  self.step_writes = 0
}

///|
/// Associative binary reduction channel (e.g. message append or sum counter).
pub struct BinOp[T] {
  mut current : T
  combine : (T, T) -> T
}

///|
/// Create a [`BinOp`] channel with initial value and combining function.
pub fn[T] BinOp::new(initial : T, combine : (T, T) -> T) -> BinOp[T] {
  { current: initial, combine, }
}

///|
/// Fold `delta` into the current value.
pub fn[T] BinOp::write(self : BinOp[T], delta : T) -> Unit {
  self.current = (self.combine)(self.current, delta)
}

///|
/// Read the accumulated value.
pub fn[T] BinOp::get(self : BinOp[T]) -> T {
  self.current
}

///|
/// Publish-subscribe topic channel: accumulates emitted items, optionally
/// clearing after every superstep.
pub struct Topic[T] {
  items : Array[T]
  accumulate : Bool
}

///|
/// Create a [`Topic`] channel.
pub fn[T] Topic::new(accumulate~ : Bool = true) -> Topic[T] {
  { items: [], accumulate, }
}

///|
/// Publish an item to the topic.
pub fn[T] Topic::publish(self : Topic[T], item : T) -> Unit {
  self.items.push(item)
}

///|
/// Read current items in publish order.
pub fn[T] Topic::items(self : Topic[T]) -> Array[T] {
  self.items.copy()
}

///|
/// End the superstep, clearing items if `accumulate` is `false`.
pub fn[T] Topic::finish_step(self : Topic[T]) -> Unit {
  if !self.accumulate {
    self.items.clear()
  }
}

///|
/// Ephemeral channel: holds a value only for the duration of one superstep.
pub struct Ephemeral[T] {
  mut value : T?
}

///|
/// Create an empty [`Ephemeral`] channel.
pub fn[T] Ephemeral::new() -> Ephemeral[T] {
  { value: None, }
}

///|
/// Set the ephemeral value for the current superstep.
pub fn[T] Ephemeral::set(self : Ephemeral[T], value : T) -> Unit {
  self.value = Some(value)
}

///|
/// Read the current ephemeral value.
pub fn[T] Ephemeral::get(self : Ephemeral[T]) -> T? {
  self.value
}

///|
/// Clear the channel at the end of the superstep.
pub fn[T] Ephemeral::finish_step(self : Ephemeral[T]) -> Unit {
  self.value = None
}
