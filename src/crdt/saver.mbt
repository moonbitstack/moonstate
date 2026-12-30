///|
/// Conflict-free distributed checkpoint saver backed by `@mooncrdt/state.LwwMap`
/// and hybrid logical clocks (`Hlc`).
pub struct CrdtSaver {
  replica : @crdtspec.ReplicaId
  mut hlc : @crdtspec.Hlc
  clock : () -> UInt64
  mut checkpoints : @crdtstate.LwwMap[String, @moonstate.Checkpoint]
  mut writes : @crdtstate.LwwMap[String, Array[Json]]
  mut vv : @crdtspec.VersionVector
}

///|
/// Construct a new replica-scoped [`CrdtSaver`].
pub fn CrdtSaver::new(replica~ : String, clock? : () -> UInt64) -> CrdtSaver {
  let id = @crdtspec.ReplicaId::new(replica)
  {
    replica: id,
    hlc: @crdtspec.Hlc::new(id),
    clock: clock.unwrap_or(() => 0UL),
    checkpoints: @crdtstate.LwwMap::new(),
    writes: @crdtstate.LwwMap::new(),
    vv: @crdtspec.VersionVector::new(),
  }
}

///|
/// Return this saver's replica identifier.
pub fn CrdtSaver::replica(self : CrdtSaver) -> @crdtspec.ReplicaId {
  self.replica
}

///|
/// Return this saver's current causal version vector.
pub fn CrdtSaver::version(self : CrdtSaver) -> @crdtspec.VersionVector {
  self.vv
}

///|
fn CrdtSaver::tick(self : CrdtSaver) -> @crdtspec.Hlc {
  self.hlc = self.hlc.tick((self.clock)())
  let _ = self.vv.increment(self.replica)
  self.hlc
}

///|
fn cp_key(thread : String, id : String) -> String {
  thread + "\u{1f}" + id
}

///|
fn cp_prefix(thread : String) -> String {
  thread + "\u{1f}"
}

///|
fn write_key(thread : String, id : String, task : String) -> String {
  thread + "\u{1f}" + id + "\u{1f}" + task
}

///|
fn write_prefix(thread : String, id : String) -> String {
  thread + "\u{1f}" + id + "\u{1f}"
}

///|
fn CrdtSaver::writes_of(
  self : CrdtSaver,
  thread : String,
  id : String,
) -> Array[@moonstate.TaskWrite]? {
  let prefix = write_prefix(thread, id)
  let out : Array[@moonstate.TaskWrite] = []
  for key, values in self.writes.iter2() {
    if key.has_prefix(prefix) {
      let task = key.unsafe_substring(start=prefix.length(), end=key.length())
      out.push(@moonstate.TaskWrite::{ task, values, })
    }
  }
  out.sort_by((a, b) => a.task.compare(b.task))
  if out.is_empty() {
    None
  } else {
    Some(out)
  }
}

///|
/// Merge all checkpoints, pending task writes, and causal metadata from `other`.
pub fn CrdtSaver::sync_from(self : CrdtSaver, other : CrdtSaver) -> Unit {
  self.checkpoints = self.checkpoints.merge(other.checkpoints)
  self.writes = self.writes.merge(other.writes)
  self.vv = self.vv.merge(other.vv)
  self.hlc = self.hlc.receive(other.hlc, (self.clock)())
}

///|
fn CrdtSaver::thread_rows(
  self : CrdtSaver,
  thread : String,
) -> Array[@moonstate.Checkpoint] {
  let prefix = cp_prefix(thread)
  let rows : Array[@moonstate.Checkpoint] = []
  for key, cp in self.checkpoints.iter2() {
    if key.has_prefix(prefix) {
      rows.push({ ..cp, writes: self.writes_of(cp.thread, cp.id), })
    }
  }
  rows.sort_by((a, b) => {
    let cmp = a.seq.compare(b.seq)
    if cmp != 0 {
      cmp
    } else {
      a.id.compare(b.id)
    }
  })
  rows
}

///|
pub impl @moonstate.Saver for CrdtSaver with fn get(self, thread, id?) -> @moonstate.Checkpoint? raise {
  match id {
    Some(cid) =>
      match self.checkpoints.get(cp_key(thread, cid)) {
        Some(cp) => Some({ ..cp, writes: self.writes_of(cp.thread, cp.id), })
        None => None
      }
    None => {
      let rows = self.thread_rows(thread)
      if rows.is_empty() {
        None
      } else {
        Some(rows[rows.length() - 1])
      }
    }
  }
}

///|
pub impl @moonstate.Saver for CrdtSaver with fn put(self, checkpoint) -> Unit raise {
  let ts = self.tick()
  self.checkpoints.put(cp_key(checkpoint.thread, checkpoint.id), checkpoint, ts)
}

///|
pub impl @moonstate.Saver for CrdtSaver with fn put_writes(
  self,
  thread,
  id,
  task,
  values,
) -> Unit raise {
  let ts = self.tick()
  self.writes.put(write_key(thread, id, task), values, ts)
}

///|
pub impl @moonstate.Saver for CrdtSaver with fn list(
  self,
  thread,
  limit?,
  before?,
) -> Array[@moonstate.Checkpoint] raise {
  let rows = self.thread_rows(thread)
  let filtered = match before {
    Some(bid) => rows.filter(cp => cp.id < bid)
    None => rows
  }
  match limit {
    Some(n) =>
      if n <= 0 || filtered.length() <= n {
        filtered
      } else {
        let start = filtered.length() - n
        filtered[start:].to_owned()
      }
    None => filtered
  }
}

///|
pub impl @moonstate.Saver for CrdtSaver with fn delete(self, thread) -> Unit raise {
  let ts = self.tick()
  let prefix = cp_prefix(thread)
  let cp_keys : Array[String] = []
  for key in self.checkpoints.keys() {
    if key.has_prefix(prefix) {
      cp_keys.push(key)
    }
  }
  for key in cp_keys {
    self.checkpoints.delete(key, ts)
  }
  let wr_keys : Array[String] = []
  for key in self.writes.keys() {
    if key.has_prefix(prefix) {
      wr_keys.push(key)
    }
  }
  for key in wr_keys {
    self.writes.delete(key, ts)
  }
}

///|
pub extend CrdtSaver with @moonstate.Saver::{get, put, put_writes, list, delete}
