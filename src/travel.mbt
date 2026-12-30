///|
/// The thread as it stands, or `None` when it has no checkpoint.
pub async fn[S : @json.FromJson, U] Graph::state(
  self : Graph[S, U],
  thread : String,
) -> Snapshot[S]? raise GraphError {
  match self.latest(thread) {
    None => None
    Some(checkpoint) =>
      Some(checkpoint.into_snapshot(json => self.decode(json)))
  }
}

///|
fn[S] Checkpoint::into_snapshot(
  self : Checkpoint,
  decode : (Json) -> S raise GraphError,
) -> Snapshot[S] raise GraphError {
  let next : Array[String] = []
  for task in self.pending {
    next.push(task.node)
  }
  {
    thread: self.thread,
    id: self.id,
    parent: self.parent,
    step: self.step,
    state: decode(self.state),
    next,
    interrupt: self.interrupt,
    created_at: self.created_at,
  }
}

///|
/// Every checkpoint of the thread, oldest first: the path a run took, including
/// the ones an `update` forked away from.
pub async fn[S : @json.FromJson, U] Graph::history(
  self : Graph[S, U],
  thread : String,
) -> Array[Snapshot[S]] raise GraphError {
  let snapshots : Array[Snapshot[S]] = []
  match self.saver {
    Some(saver) =>
      for checkpoint in load_history(saver, thread) {
        snapshots.push(checkpoint.into_snapshot(json => self.decode(json)))
      }
    None => ()
  }
  snapshots
}

///|
/// Write `update` into the thread's latest state as if a node had written it,
/// and queue `as_node` — or, when absent, the tasks of the step that produced
/// the checkpoint — to run next.
pub async fn[S : @json.ToJson + @json.FromJson, U] Graph::update(
  self : Graph[S, U],
  thread : String,
  update : U,
  as_node? : String,
) -> Unit raise GraphError {
  let checkpoint = match self.latest(thread) {
    Some(checkpoint) => checkpoint
    None => raise GraphError::MissingThread(thread~)
  }
  let state = (self.merge)(self.decode(checkpoint.state), update)
  let pending : Array[Pending] = match as_node {
    Some(node) => {
      if !self.nodes.contains(node) {
        raise GraphError::MissingNode(node~)
      }
      let next : Array[String] = []
      for to in self.successors(node) {
        push_unique(next, to)
      }
      for route in self.routes_of(node) {
        for to in route_from(route, state) {
          push_unique(next, to)
        }
      }
      next.map(node => ({ node, input: None, } : Pending))
    }
    None =>
      if checkpoint.pending.length() > 0 {
        checkpoint.pending
      } else {
        match self.saver {
          Some(saver) =>
            match load_history(saver, thread, limit=2) {
              [previous, _] if previous.pending.length() > 0 => previous.pending
              _ => [{ node: self.entry, input: None, }]
            }
          None => [{ node: self.entry, input: None, }]
        }
      }
  }
  let record : Checkpoint = {
    thread,
    id: "cp-" + pad6(checkpoint.seq + 1),
    parent: Some(checkpoint.id),
    seq: checkpoint.seq + 1,
    step: 0,
    state: @json.to_json(state),
    pending,
    interrupt: None,
    created_at: (self.clock)(),
    writes: None,
  }
  match self.saver {
    Some(saver) => save(saver, record)
    None => ()
  }
}

///|
/// Fork a new independent thread from a specific historical checkpoint on
/// `from_thread`, optionally applying `patch` without mutating the source
/// thread's history.
pub async fn[S : @json.ToJson + @json.FromJson, U] Graph::fork(
  self : Graph[S, U],
  from_thread~ : String,
  checkpoint_id~ : String,
  to_thread~ : String,
  patch? : U,
) -> Snapshot[S] raise GraphError {
  let saver = match self.saver {
    Some(s) => s
    None => raise GraphError::MissingThread(thread=from_thread)
  }
  let source = match
    (saver.get(from_thread, id=checkpoint_id) catch {
      error => raise GraphError::Backend(reason=error_text(error))
    }) {
    Some(cp) => cp
    None => raise GraphError::MissingThread(thread=from_thread)
  }
  let base_state = self.decode(source.state)
  let next_state = match patch {
    Some(u) => (self.merge)(base_state, u)
    None => base_state
  }
  let record : Checkpoint = {
    thread: to_thread,
    id: "cp-000001",
    parent: Some(source.id),
    seq: 1,
    step: source.step,
    state: @json.to_json(next_state),
    pending: source.pending,
    interrupt: None,
    created_at: (self.clock)(),
    writes: None,
  }
  save(saver, record)
  record.into_snapshot(json => self.decode(json))
}

///|
/// Replay from a historical `checkpoint_id` on `thread` into an isolated
/// replay thread (or `to_thread`), optionally applying `patch` and stopping
/// right before any node named in `stop_before`.
pub async fn[
  S : @json.ToJson + @json.FromJson,
  U : @json.ToJson + @json.FromJson,
] Graph::replay_from(
  self : Graph[S, U],
  thread~ : String,
  checkpoint_id~ : String,
  to_thread? : String,
  patch? : U,
  as_node? : String,
  stop_before~ : Array[String] = [],
) -> Snapshot[S] raise GraphError {
  let saver = match self.saver {
    Some(s) => s
    None => raise GraphError::MissingThread(thread~)
  }
  let source = match
    (saver.get(thread, id=checkpoint_id) catch {
      error => raise GraphError::Backend(reason=error_text(error))
    }) {
    Some(cp) => cp
    None => raise GraphError::MissingThread(thread~)
  }
  let replay_thread = to_thread.unwrap_or(thread + ":replay:" + checkpoint_id)
  let base_state = self.decode(source.state)
  let start_state = match patch {
    Some(u) => (self.merge)(base_state, u)
    None => base_state
  }
  let pending : Array[Pending] = match as_node {
    Some(node) => {
      if !self.nodes.contains(node) {
        raise GraphError::MissingNode(node~)
      }
      let next : Array[String] = []
      for to in self.successors(node) {
        push_unique(next, to)
      }
      for route in self.routes_of(node) {
        for to in route_from(route, start_state) {
          push_unique(next, to)
        }
      }
      next.map(n => ({ node: n, input: None, } : Pending))
    }
    None => source.pending
  }
  let seeded : Checkpoint = {
    thread: replay_thread,
    id: "cp-000001",
    parent: Some(source.id),
    seq: 1,
    step: source.step,
    state: @json.to_json(start_state),
    pending,
    interrupt: None,
    created_at: (self.clock)(),
    writes: None,
  }
  save(saver, seeded)
  let session = self.reopen(replay_thread, seeded, _ => (), None, json => {
    self.decode(json)
  })
  let _ = drive({ ..session, resumed: false, stop_before, })
  match self.state(replay_thread) {
    Some(snap) => snap
    None => seeded.into_snapshot(json => self.decode(json))
  }
}

///|
/// Structural comparison between two historical snapshots.
pub(all) struct SnapshotDiff {
  left_id : String
  right_id : String
  step_delta : Int32
  state_changed : Bool
  next_changed : Bool
}

///|
/// Compare two snapshots for step delta, serialized state change, and next queue change.
pub fn[S : @json.ToJson] diff_snapshots(
  left : Snapshot[S],
  right : Snapshot[S],
) -> SnapshotDiff {
  {
    left_id: left.id,
    right_id: right.id,
    step_delta: right.step - left.step,
    state_changed: @json.to_json(left.state) != @json.to_json(right.state),
    next_changed: left.next != right.next,
  }
}

///|
/// Run a compiled graph as one node of another.
async fn[T : @json.ToJson + @json.FromJson, V : @json.ToJson + @json.FromJson] Graph::run_nested(
  self : Graph[T, V],
  input : T,
  thread : String,
  inherited : &Saver?,
) -> T raise GraphError {
  let session = {
    ..self.fresh(thread, input, _ => ()),
    saver: match self.saver {
      Some(saver) => Some(saver)
      None => inherited
    },
  }
  drive(session)
}
