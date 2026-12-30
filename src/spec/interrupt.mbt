///|
/// Typed human-in-the-loop decision returned when resuming an interrupt.
pub(all) enum Decision[T] {
  Approve
  Edit(T)
  Reject(reason~ : String)
}

///|
/// Encode a typed [`Decision`] into JSON for transport through `resume_with`.
pub fn[T : @json.ToJson] Decision::to_json(self : Decision[T]) -> Json {
  match self {
    Approve => { "kind": "approve" }
    Edit(value) => { "kind": "edit", "value": @json.to_json(value) }
    Reject(reason~) => { "kind": "reject", "reason": reason }
  }
}

///|
/// Decode a typed [`Decision`] from JSON carried by `Run::answer`.
pub fn[T : @json.FromJson] Decision::from_json(
  json : Json,
) -> Decision[T] raise GraphError {
  guard json is Object(fields) else {
    raise GraphError::Unreadable(reason="decision is not a JSON object")
  }
  let kind = match fields.get("kind") {
    Some(String(k)) => k
    _ => raise GraphError::Unreadable(reason="decision missing 'kind'")
  }
  match kind {
    "approve" => Approve
    "edit" => {
      let raw = match fields.get("value") {
        Some(v) => v
        None =>
          raise GraphError::Unreadable(reason="edit decision missing 'value'")
      }
      let value : T = @json.from_json(raw) catch {
        error =>
          raise GraphError::Unreadable(
            reason="edit decision value: " + error_text(error),
          )
      }
      Edit(value)
    }
    "reject" => {
      let reason = match fields.get("reason") {
        Some(String(r)) => r
        _ =>
          raise GraphError::Unreadable(
            reason="reject decision missing 'reason'",
          )
      }
      Reject(reason~)
    }
    _ => raise GraphError::Unreadable(reason="unknown decision kind: " + kind)
  }
}

///|
/// Structured typed interrupt request emitted by a node for human review.
pub(all) struct InterruptReq[Req] {
  id : String
  payload : Req
}

///|
/// Build an [`InterruptReq`] and convert it into `Step::Interrupt(Json)`.
pub fn[Req : @json.ToJson, S, U] interrupt_step(
  id~ : String,
  payload : Req,
) -> Step[S, U] {
  Step::Interrupt({ "id": id, "payload": @json.to_json(payload) })
}

///|
/// Read a typed [`Decision`] from `Run::answer`, or `None` when not yet resumed.
pub fn[Res : @json.FromJson] Run::decision(
  self : Run,
) -> Decision[Res]? raise GraphError {
  match self.answer {
    Some(json) => Some(Decision::from_json(json))
    None => None
  }
}

///|
/// Apply decoded steps of one superstep in deterministic task order.
async fn[S, U] apply_steps(
  sess : Session[S, U],
  steps_of : Map[String, Array[Step[S, U]]],
) -> (S, Array[Queued[S]], Array[String], (Int32, Json)?) raise GraphError {
  let mut state = sess.state
  let next : Array[Queued[S]] = []
  let commanded : Array[String] = []
  let mut halted_at : (Int32, Json)? = None
  for index = 0; index < sess.pending.length(); index = index + 1 {
    let task = sess.pending[index]
    let key = task_key(sess.step, index, task.node)
    let steps = steps_of[key]
    let mut cut = false
    for step in steps {
      match step {
        Write(update) => {
          state = (sess.merge)(state, update)
          report(sess.on, Updates(node=task.node, update))
        }
        Goto(to) => {
          push_unique(commanded, task.node)
          push_planned(next, to)
        }
        Send(to, input) => {
          push_unique(commanded, task.node)
          next.push({ node: to, input: Some(input), })
        }
        Interrupt(value) => {
          halted_at = Some((index, value))
          cut = true
        }
      }
      if cut {
        break
      }
    }
    if cut {
      break
    }
    match sess.customs.get(key) {
      Some(buffer) =>
        for value in buffer {
          report(sess.on, Custom(node=task.node, value))
        }
      None => ()
    }
    report(sess.on, Finished(node=task.node))
  }
  (state, next, commanded, halted_at)
}

///|
/// Persist an interrupted superstep snapshot and raise `GraphError::Interrupted`.
async fn[S : @json.ToJson, U] halt_session(
  sess : Session[S, U],
  id : String,
  state : S,
  stopped_at : Int32,
  value : Json,
) -> Unit raise GraphError {
  sess.state = state
  let rest : Array[Queued[S]] = []
  for index = stopped_at; index < sess.pending.length(); index = index + 1 {
    rest.push(sess.pending[index])
  }
  sess.pending = rest
  sess.parent = Some(id)
  let checkpoint = sess.checkpoint(id, sess.seq - 1, Some(value))
  match sess.saver {
    Some(saver) => save(saver, checkpoint)
    None => ()
  }
  report(sess.on, Interrupted(value))
  raise GraphError::Interrupted(thread=sess.thread, value~)
}

///|
/// Continue a thread that stopped at an interrupt, handing the waiting node
/// `answer` through `Run::answer`.
pub async fn[
  S : @json.ToJson + @json.FromJson,
  U : @json.ToJson + @json.FromJson,
] Graph::resume_with(
  self : Graph[S, U],
  thread : String,
  answer : Json,
) -> S raise GraphError {
  self.resume_stream(thread, answer, _ => ())
}

///|
/// `resume_with`, with every event of the continued run reported to `on`.
pub async fn[
  S : @json.ToJson + @json.FromJson,
  U : @json.ToJson + @json.FromJson,
] Graph::resume_stream(
  self : Graph[S, U],
  thread : String,
  answer : Json,
  on : async (Event[S, U]) -> Unit,
) -> S raise GraphError {
  let checkpoint = match self.latest(thread) {
    Some(checkpoint) => checkpoint
    None => raise GraphError::MissingThread(thread~)
  }
  if checkpoint.pending.length() == 0 {
    raise GraphError::NotInterrupted(thread~)
  }
  let session = self.reopen(thread, checkpoint, on, Some(answer), json => {
    self.decode(json)
  })
  drive(session)
}

///|
/// Resume one or more concurrent interrupts by `interrupt_id -> answer` map.
/// Completed upstream and sibling tasks are preserved without re-running.
pub async fn[
  S : @json.ToJson + @json.FromJson,
  U : @json.ToJson + @json.FromJson,
] Graph::resume_many(
  self : Graph[S, U],
  thread : String,
  answers : Map[String, Json],
) -> S raise GraphError {
  self.resume_with(thread, Json::object(answers))
}
