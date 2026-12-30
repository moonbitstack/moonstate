///|
async fn[S : @json.ToJson + @json.FromJson, U : @json.ToJson + @json.FromJson] run_batch(
  sess : Session[S, U],
  id : String,
  todo : Array[Int32],
) -> Map[String, Array[Step[S, U]]] raise GraphError {
  let steps_of : Map[String, Array[Step[S, U]]] = Map([])
  let mut attempt : Int32 = 0
  let mut remaining = todo
  while remaining.length() > 0 {
    let works : Array[Work] = []
    for index in remaining {
      works.push(sess.work(index, attempt))
    }
    let done = execute(sess.executor, works)
    if done.length() != remaining.length() {
      raise GraphError::Backend(
        reason="executor returned " +
          done.length().to_string() +
          " results for " +
          remaining.length().to_string() +
          " tasks",
      )
    }
    let again : Array[Int32] = []
    for at = 0; at < remaining.length(); at = at + 1 {
      let index = remaining[at]
      let result = done[at]
      match result.error {
        Some(message) => {
          let attempts = match sess.graph.retry_of(sess.pending[index].node) {
            Some(retry) => retry.attempts
            None => 1
          }
          if attempt + 1 >= attempts {
            raise GraphError::NodeFailed(
              node=sess.pending[index].node,
              message~,
            )
          }
          again.push(index)
        }
        None => {
          let key = task_key(sess.step, index, sess.pending[index].node)
          let raw = result.values.unwrap_or([])
          sess.replay[key] = raw
          steps_of[key] = decode_steps(raw)
          match sess.saver {
            Some(saver) =>
              if !asks_to_stop(steps_of[key]) {
                note_writes(saver, sess.thread, id, key, raw)
              }
            None => ()
          }
        }
      }
    }
    attempt = attempt + 1
    if again.length() > 0 {
      match sess.graph.retry_of(sess.pending[again[0]].node) {
        Some(retry) => {
          let ms = retry.delay_for(attempt)
          if ms > 0 {
            pause(ms)
          }
        }
        None => ()
      }
    }
    remaining = again
  }
  steps_of
}

///|
async fn[S, U] next_frontier(
  sess : Session[S, U],
  state : S,
  commanded : Array[String],
  next : Array[Queued[S]],
) -> Array[Queued[S]] raise GraphError {
  let triggered : Array[String] = []
  for task in sess.pending {
    push_unique(triggered, task.node)
  }
  let planned : Array[String] = []
  for name in triggered {
    if commanded.contains(name) {
      continue
    }
    for to in sess.graph.successors(name) {
      push_unique(planned, to)
    }
    for route in sess.graph.routes_of(name) {
      for to in route_from(route, state) {
        push_unique(planned, to)
      }
    }
  }
  for join in sess.graph.joins {
    let (from, to) = join
    let mut ready = true
    for name in from {
      if !triggered.contains(name) {
        ready = false
      }
    }
    if ready {
      push_unique(planned, to)
    } else {
      let kept : Array[String] = []
      for name in planned {
        if name != to {
          kept.push(name)
        }
      }
      planned.clear()
      for name in kept {
        planned.push(name)
      }
    }
  }
  let pending : Array[Queued[S]] = []
  for task in next {
    if task.input is Some(_) || !has_planned(pending, task.node) {
      pending.push(task)
    }
  }
  for name in planned {
    if !has_planned(pending, name) {
      pending.push({ node: name, input: None, })
    }
  }
  pending
}

///|
/// Run the thread until no task is queued or a breakpoint/interrupt halts it.
async fn[S : @json.ToJson + @json.FromJson, U : @json.ToJson + @json.FromJson] drive(
  sess : Session[S, U],
) -> S raise GraphError {
  let mut fresh_superstep = !sess.resumed
  while sess.pending.length() > 0 {
    if sess.cancelled.val {
      raise GraphError::Cancelled(thread=sess.thread)
    }
    if sess.stop_before.length() > 0 {
      for task in sess.pending {
        if sess.stop_before.contains(task.node) {
          let id = "cp-" + pad6(sess.seq)
          let cp = sess.checkpoint(id, sess.seq, Some(Json::string(task.node)))
          sess.current = id
          sess.seq = sess.seq + 1
          match sess.saver {
            Some(saver) => save(saver, cp)
            None => ()
          }
          report(sess.on, Interrupted(Json::string(task.node)))
          return sess.state
        }
      }
    }
    if sess.step >= sess.limit {
      raise GraphError::StepLimit(limit=sess.limit)
    }
    if fresh_superstep {
      let id = "cp-" + pad6(sess.seq)
      let checkpoint = sess.checkpoint(id, sess.seq, None)
      sess.current = id
      sess.seq = sess.seq + 1
      match sess.saver {
        Some(saver) => save(saver, checkpoint)
        None => ()
      }
    }
    let id = sess.current
    for task in sess.pending {
      report(sess.on, Started(node=task.node))
    }
    let todo : Array[Int32] = []
    for index = 0; index < sess.pending.length(); index = index + 1 {
      let key = task_key(sess.step, index, sess.pending[index].node)
      if !sess.replay.contains(key) {
        todo.push(index)
      }
    }
    let steps_of = run_batch(sess, id, todo)
    for index = 0; index < sess.pending.length(); index = index + 1 {
      let key = task_key(sess.step, index, sess.pending[index].node)
      if !steps_of.contains(key) {
        steps_of[key] = decode_steps(sess.replay.get(key).unwrap_or([]))
      }
    }
    let (state, next, commanded, halted_at) = apply_steps(sess, steps_of)
    match halted_at {
      Some((stopped_at, value)) =>
        halt_session(sess, id, state, stopped_at, value)
      None => ()
    }
    let pending = next_frontier(sess, state, commanded, next)
    sess.state = state
    sess.pending = pending
    sess.step = sess.step + 1
    sess.parent = Some(id)
    sess.replay = Map([])
    sess.customs = Map([])
    fresh_superstep = true
    report(sess.on, Values(state))
  }
  match sess.saver {
    Some(saver) => {
      let id = "cp-" + pad6(sess.seq)
      let checkpoint = sess.checkpoint(id, sess.seq, None)
      sess.seq = sess.seq + 1
      save(saver, checkpoint)
    }
    None => ()
  }
  sess.state
}

///|
fn[S : @json.FromJson, U] Graph::decode(
  _self : Graph[S, U],
  json : Json,
) -> S raise GraphError {
  @json.from_json(json) catch {
    error =>
      raise GraphError::Unreadable(
        reason="checkpoint state: " + error_text(error),
      )
  }
}

///|
async fn[S, U] Graph::latest(
  self : Graph[S, U],
  thread : String,
) -> Checkpoint? raise GraphError {
  match self.saver {
    Some(saver) => load_latest(saver, thread)
    None => None
  }
}

///|
fn[S, U] Graph::fresh(
  self : Graph[S, U],
  thread : String,
  state : S,
  on : async (Event[S, U]) -> Unit,
) -> Session[S, U] {
  {
    graph: self,
    thread,
    on,
    executor: self.executor,
    saver: self.saver,
    merge: self.merge,
    limit: self.limit,
    clock: self.clock,
    state,
    pending: [{ node: self.entry, input: None, }],
    step: 0,
    seq: 0,
    current: "",
    parent: None,
    resumed: false,
    answer: None,
    replay: Map([]),
    customs: Map([]),
    replay_writes: [],
    cancelled: Ref(false),
    stop_before: [],
  }
}

///|
fn[S, U] Graph::reopen(
  self : Graph[S, U],
  thread : String,
  checkpoint : Checkpoint,
  on : async (Event[S, U]) -> Unit,
  answer : Json?,
  decode : (Json) -> S raise GraphError,
) -> Session[S, U] raise GraphError {
  let pending : Array[Queued[S]] = []
  for task in checkpoint.pending {
    pending.push({
      node: task.node,
      input: match task.input {
        Some(json) => Some(decode(json))
        None => None
      },
    })
  }
  let writes = checkpoint.writes.unwrap_or([])
  {
    graph: self,
    thread,
    on,
    executor: self.executor,
    saver: self.saver,
    merge: self.merge,
    limit: self.limit,
    clock: self.clock,
    state: decode(checkpoint.state),
    pending,
    step: checkpoint.step,
    seq: checkpoint.seq + 1,
    current: checkpoint.id,
    parent: Some(checkpoint.id),
    resumed: true,
    answer,
    replay: writes_map(writes),
    customs: Map([]),
    replay_writes: writes,
    cancelled: Ref(false),
    stop_before: [],
  }
}

///|
async fn[S : @json.FromJson, U] Graph::open(
  self : Graph[S, U],
  thread : String,
  input : U?,
  on : async (Event[S, U]) -> Unit,
) -> Session[S, U] raise GraphError {
  match self.latest(thread) {
    Some(checkpoint) =>
      if checkpoint.pending.length() > 0 {
        self.reopen(thread, checkpoint, on, None, json => self.decode(json))
      } else {
        let state = match input {
          Some(update) => (self.merge)(self.decode(checkpoint.state), update)
          None => self.decode(checkpoint.state)
        }
        let carried = {
          ..checkpoint,
          pending: [{ node: self.entry, input: None, }],
        }
        let session = self.reopen(thread, carried, on, None, json => {
          self.decode(json)
        })
        { ..session, state, step: 0, resumed: false, }
      }
    None => {
      let state = match input {
        Some(update) => (self.merge)(self.initial, update)
        None => self.initial
      }
      self.fresh(thread, state, on)
    }
  }
}

///|
/// Run `input` through the graph under `thread` and return the final state.
pub async fn[
  S : @json.ToJson + @json.FromJson,
  U : @json.ToJson + @json.FromJson,
] Graph::run(
  self : Graph[S, U],
  input : U,
  thread? : String,
) -> S raise GraphError {
  self.stream(input, _ => (), thread?)
}

///|
/// `run`, with every event reported to `on` as it happens.
pub async fn[
  S : @json.ToJson + @json.FromJson,
  U : @json.ToJson + @json.FromJson,
] Graph::stream(
  self : Graph[S, U],
  input : U,
  on : async (Event[S, U]) -> Unit,
  thread? : String,
) -> S raise GraphError {
  let thread = thread.unwrap_or("default")
  let session = self.open(thread, Some(input), on)
  drive(session)
}
